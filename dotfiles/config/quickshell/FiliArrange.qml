pragma Singleton
// Disposition (fili-arrange): lay out the windows of the workspace from one typed line. Mod+G runs
// `fili-shell arrange`, which opens this modal on the windows on screen, cursor at the end: one usually starts from them
// (a letter typed then adds a column on the right, ↓ a window below; Backspace clears the line to start from nothing).
// Type the start of an application's name; the best match shows as grey text after the cursor (open windows first, then
// the applications most used). → (or |) accepts it and starts a column on the right, ↓ (or /) puts the next one below in
// the same column, + next to it as a tab, Tab offers the next match (another window of the same application, then "open a
// new one"), `:` then the views the application declares (Facteur:new), Alt+← / Alt+→ narrows or widens the column of the
// name under the cursor (a `60%` in the line), Enter applies, Ctrl+S keeps the line under a name (`@name` applies it
// later), Escape closes, Ctrl+Z puts back the layout the last Disposition replaced. With the line empty the saved layouts
// and the recent ones (ranked for now) are listed: ↓ / ↑ choose, Enter applies. A sketch under the line shows the columns
// as they will be. The names, the windows, the applications, their views and the history come from
// `fili-arrange --state`; the layout is applied by `fili-arrange` (same grammar, docs/plan-arrange.md), which is usable
// without this modal.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.bar

Singleton {
    id: ar
    property bool open: false
    // What fili-arrange --state answered (windows by recent use, applications by use, history ranked for now)
    property string current: ""
    property var windows: []
    property var apps: []
    property var history: []
    property var saved: []
    property bool canUndo: false
    property bool loaded: false
    // Line typed, cursor position (both mirrored from the input so the logic can be tested without it)
    property string text: ""
    property int cursor: 0
    // The line is still the windows on screen read at the opening (cursor at the end, nothing typed yet)
    property bool untouched: true
    // Row of the list (saved layouts, then recent ones) chosen with ↓ / ↑, -1 = none
    property int pick: -1
    // Tab choices: { token index: { raw, key } } (the match "w:ID" or "a:Name" chosen for that token while its name stays raw)
    property var choices: ({})
    // Message under the line (an item that names nothing), cleared by typing; notice: a result (saved)
    property string error: ""
    property string notice: ""
    // Enter took the name being typed (completed, its list closed): the next Enter applies the layout
    property bool accepted: false
    // Ctrl+S: the name field is shown, the line is saved under what is typed there
    property bool naming: false

    // A line "@name": the saved layout it names (the sketch shows it, Enter applies it), else null
    readonly property var savedRef: {
        const s = text.trim();
        if (!s.startsWith("@"))
            return null;
        return savedMatches(s.slice(1))[0] ?? null;
    }
    readonly property var parsed: parse(savedRef ? savedRef.layout : text.trim().startsWith("@") ? "" : text)
    readonly property var resolved: resolveAll(parsed, choices)
    readonly property var widths: sharesOf(parsed)
    // Index of the token under the cursor (the one Tab and the grey text are about), -1 = none
    readonly property int active: savedRef || text.trim().startsWith("@") ? -1 : activeToken(parsed, cursor)
    // The list of the empty line: saved layouts first, then recent ones ({ name, layout }, name "" for a recent one)
    readonly property var rows: saved.map(s => ({ name: s.name, layout: s.layout })).concat(history.map(h => ({ name: "", layout: h })))
    readonly property bool listing: text.trim() === "" && rows.length > 0
    readonly property string ghost: ghostText()
    // Every match of the name being typed, listed under the line when there is a choice (two windows of Chrome, a new
    // one; the views after `:`): { list, at, views } (at = the one taken), or null
    readonly property var matches: {
        if (untouched || accepted || naming || active < 0)
            return null;
        const t = parsed.tokens[active], r = resolved[active];
        if (!r || r.kind === "none")
            return null;
        if (t.view !== null && t.title === null) {
            const vs = viewMatches(t, r);
            if (vs.length === 0)
                return null;
            return { list: vs.map(v => ({ kind: "view", name: v.name, label: v.label, icon: r.icon })), at: Math.max(0, vs.findIndex(v => v.name === t.view)), views: true };
        }
        if (r.list.length < 2)
            return null;
        return { list: r.list, at: Math.max(0, r.list.findIndex(c => keyOf(c) === keyOf(r))), views: false };
    }

    readonly property string output: {
        const wsId = Niri.focused?.workspace_id ?? -1;
        const ws = Niri.workspaces.find(w => w.id === wsId) ?? Niri.workspaces.find(w => w.is_focused);
        return ws ? ws.output : "";
    }

    signal reset

    // ------------------------------------------------------------ text

    function fold(s) {
        return String(s ?? "").normalize("NFKD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
    }
    // 3 exact, 2 word prefix, 1 letters in order, 0 no match (same rule as fili-arrange)
    function score(query, ...names) {
        const q = fold(query);
        if (!q)
            return 0;
        let best = 0;
        for (const raw of names) {
            const n = fold(raw);
            if (!n)
                continue;
            if (n === q)
                return 3;
            if (n.startsWith(q) || n.split(/[\s\-_.]+/).some(w => w.startsWith(q))) {
                best = Math.max(best, 2);
                continue;
            }
            let i = 0;
            for (const c of n)
                if (c === q[i])
                    i++;
            if (i === q.length)
                best = Math.max(best, 1);
        }
        return best;
    }

    // Line -> { columns: [[token]], tokens: [token], tabbed: [bool], given: [width|null] }; a token: { raw, start, end,
    // name, title, view, id, width, col, row }. | and → start a column, / and ↓ a row, + a tab (the column is tabbed);
    // inside double quotes they are text. view is "" right after a `:`, null without one.
    function parse(s) {
        const tokens = [], columns = [[]], tabbed = [false], given = [null];
        let start = 0, quoted = false, col = 0;
        const push = end => {
            const raw = s.slice(start, end);
            const lead = raw.length - raw.replace(/^\s+/, "").length;
            const body = raw.trim();
            if (body) {
                const m = body.match(/^([^:#"]+?)\s*(?:(:)\s*(?:"([^"]*)"?|([^#"\s][^#"]*?))?)?\s*(?:#(\d+))?(?:\s*(\d{1,3})\s*%)?$/);
                const t = { i: tokens.length, raw: body, start: start + lead, end: start + lead + body.length, col: col, row: columns[col].length,
                    name: m ? m[1].trim() : body, title: m && m[3] !== undefined ? m[3] : null,
                    view: m && m[2] && m[3] === undefined ? (m[4] ?? "").trim() : null,
                    id: m && m[5] ? Number(m[5]) : null, width: m && m[6] ? Number(m[6]) : null, bad: !m };
                if (t.width !== null)
                    given[col] = Math.max(5, Math.min(100, t.width));
                columns[col].push(t);
                tokens.push(t);
            }
        };
        for (let i = 0; i < s.length; i++) {
            const c = s[i];
            if (c === '"')
                quoted = !quoted;
            else if (!quoted && (c === "|" || c === "→" || c === "/" || c === "↓" || c === "+")) {
                push(i);
                start = i + 1;
                if (c === "+")
                    tabbed[col] = true;
                if ((c === "|" || c === "→") && columns[col].length > 0) {
                    columns.push([]);
                    tabbed.push(false);
                    given.push(null);
                    col++;
                }
            }
        }
        push(s.length);
        const keep = columns.map(c => c.length > 0);
        return { columns: columns.filter((c, k) => keep[k]), tokens: tokens, tabbed: tabbed.filter((c, k) => keep[k]), given: given.filter((c, k) => keep[k]) };
    }
    // Width of each column in percent: the given ones, the others share what they leave (same rule as fili-arrange)
    function sharesOf(p) {
        const n = p.columns.length;
        if (n === 0)
            return [];
        const free = p.given.filter(w => w === null).length;
        const left = 100 - p.given.reduce((a, w) => a + (w ?? 0), 0);
        let each = free ? left / free : 0;
        if (free && each < 100 / n / 3)
            each = 100 / n;
        return p.given.map(w => w ?? each);
    }

    function activeToken(p, pos) {
        for (let i = 0; i < p.tokens.length; i++)
            if (pos >= p.tokens[i].start && pos <= p.tokens[i].end)
                return i;
        return -1;
    }

    // ------------------------------------------------------------ names

    // Matches of a token, best match first; at equal match, open windows (by recent use) not taken by another token come
    // before the applications to open (by use)
    function candidates(t, taken) {
        if (!t || t.bad)
            return [];
        const all = windows.filter(w => !taken.has(w.id)).map(w => ({ s: score(t.name, w.name, w.app_id), win: 1,
                    c: { kind: "window", id: w.id, name: w.name, title: w.title, icon: w.icon, minimized: w.minimized, views: w.views ?? [] } }))
            .filter(x => x.s > 0 && (t.title === null || fold(x.c.title).includes(fold(t.title))));
        if (t.title === null)
            for (const a of apps) {
                const s = score(t.name, a.name);
                if (s > 0)
                    all.push({ s: s, win: 0, c: { kind: "app", name: a.name, icon: a.icon, views: a.views ?? [] } });
            }
        all.forEach((x, i) => x.at = i);
        all.sort((a, b) => b.s - a.s || b.win - a.win || a.at - b.at);
        return all.map(x => x.c);
    }

    function keyOf(c) {
        return c.kind === "window" ? "w:" + c.id : "a:" + c.name;
    }
    // One match per token, left to right (explicit #id first, as fili-arrange does): { kind, id, name, title, icon, views,
    // list, view } or { kind: "none", list: [] }; list = the matches Tab walks; the Tab choice of a token wins while its
    // name is unchanged; view = the declared view the text after `:` names ({ name, label }; the first one right after
    // the `:`, for the grey text), else null
    function resolveAll(p, picks) {
        const taken = new Set(), out = [];
        for (const t of p.tokens)
            if (t.id !== null && windows.some(w => w.id === t.id))
                taken.add(t.id);
        p.tokens.forEach((t, i) => {
            const w = t.id !== null ? windows.find(w => w.id === t.id) : undefined;
            let r;
            if (w) {
                r = { kind: "window", id: w.id, name: w.name, title: w.title, icon: w.icon, minimized: w.minimized, views: w.views ?? [] };
                r.list = [Object.assign({}, r)];
            } else {
                const list = candidates(t, taken);
                const pk = picks[i] && picks[i].raw === t.name ? picks[i].key : "";
                r = Object.assign({}, list.find(c => keyOf(c) === pk) ?? list[0] ?? { kind: "none", name: t.name, views: [] });
                r.list = list;
                if (r.kind === "window")
                    taken.add(r.id);
            }
            r.view = t.view === null ? null : (r.views ?? []).find(v => v.name === t.view) ?? viewMatches(t, r)[0] ?? null;
            out.push(r);
        });
        return out;
    }
    // The declared views a token's text after `:` can mean, best first (all of them right after `:` or on an exact name,
    // so Tab walks them all)
    function viewMatches(t, r) {
        const views = r?.views ?? [];
        if (t.view === null)
            return [];
        if (t.view === "" || views.some(v => v.name === t.view))
            return views;
        return views.map((v, k) => ({ v: v, s: score(t.view, v.name, v.label), k: k })).filter(x => x.s > 0)
            .sort((a, b) => b.s - a.s || a.k - b.k).map(x => x.v);
    }
    // The saved layouts a typed name (after @) can mean, best first
    function savedMatches(q) {
        if (fold(q) === "")
            return saved.slice();
        return saved.map((s, k) => ({ s: s, n: score(q, s.name), k: k })).filter(x => x.n > 0).sort((a, b) => b.n - a.n || a.k - b.k).map(x => x.s);
    }

    // Grey text after the cursor: the rest of the name when the typed text starts it, else the whole name; the title too
    // when the application has several windows; after `:`, the rest of the view and its label; after `@`, the saved name
    function ghostText() {
        if (untouched || cursor !== text.length)
            return "";
        if (text.trim().startsWith("@")) {
            const q = text.trim().slice(1), s = savedRef;
            if (!s)
                return "";
            const rest = fold(s.name).startsWith(fold(q)) ? s.name.slice(q.length) : "  " + s.name;
            return rest + "  ·  " + s.layout;
        }
        if (active < 0)
            return "";
        const t = parsed.tokens[active], r = resolved[active];
        if (!t || !r || r.kind === "none" || t.title !== null || t.id !== null)
            return "";
        if (t.view !== null) {
            const v = r.view;
            if (!v)
                return "";
            return (v.name === t.view ? "" : fold(v.name).startsWith(fold(t.view)) ? v.name.slice(t.view.length) : "  " + v.name) + "  ·  " + v.label;
        }
        // After a width the cursor is past the name: nothing to complete there
        if (t.width !== null)
            return "";
        const more = r.kind === "window" && windows.filter(w => w.name === r.name).length > 1 ? "  ·  " + r.title : "";
        if (fold(r.name) === fold(t.name))
            return more;
        return (fold(r.name).startsWith(fold(t.name)) ? r.name.slice(t.name.length) : "  " + r.name) + more;
    }

    // ------------------------------------------------------------ editing

    function setText(s, pos) {
        text = s;
        cursor = pos === undefined ? s.length : pos;
        untouched = false;
        accepted = false;
        pick = -1;
        error = "";
        notice = "";
        reset();
    }
    // The typed text of the active token becomes the name it resolves to (its Tab choice stays with it), or its view
    // the declared view; after @, the saved name
    function complete() {
        if (text.trim().startsWith("@")) {
            if (savedRef)
                setText("@" + savedRef.name);
            return;
        }
        if (active < 0)
            return;
        const t = parsed.tokens[active], r = resolved[active];
        if (!r || r.kind === "none" || t.title !== null || t.id !== null)
            return;
        if (t.view !== null) {
            if (!r.view)
                return;
            const s = text.slice(0, t.start) + r.name + ":" + r.view.name + (t.width !== null ? " " + t.width + "%" : "");
            const next = Object.assign({}, choices);
            next[active] = { raw: r.name, key: keyOf(r) };
            choices = next;
            setText(s + text.slice(t.end), s.length);
            return;
        }
        const width = t.width !== null ? " " + t.width + "%" : "";
        const s = text.slice(0, t.start) + r.name + width + text.slice(t.end);
        const next = Object.assign({}, choices);
        next[active] = { raw: r.name, key: keyOf(r) };
        choices = next;
        setText(s, t.start + r.name.length + width.length);
    }
    // → / ↓ / +: accept the active token, then a new column (sep "|"), a row below ("/") or a tab ("+")
    function separate(sep) {
        if (untouched) {
            untouched = false;
            cursor = text.length;
        }
        if (text.trim().startsWith("@"))
            return;
        complete();
        const base = text.replace(/\s+$/, "");
        if (base === "" || /[|/+]$/.test(base))
            return;
        setText(base + " " + sep + " ");
    }
    // A click in the list of matches: that one for the active token (a window, a new one, or a view)
    function choose(k) {
        const m = matches;
        if (!m || k < 0 || k >= m.list.length)
            return;
        const t = parsed.tokens[active];
        if (m.views) {
            const s = text.slice(0, t.start) + t.name + ":" + m.list[k].name + (t.width !== null ? " " + t.width + "%" : "");
            setText(s + text.slice(t.end), s.length);
            return;
        }
        const next = Object.assign({}, choices);
        next[active] = { raw: t.name, key: keyOf(m.list[k]) };
        choices = next;
    }
    // Enter: first takes the name being typed (completion, choice in the list), then applies the layout
    function enter() {
        if (!untouched && !accepted && pick < 0 && (ghost !== "" || matches !== null) && (active >= 0 || savedRef)) {
            complete();
            accepted = true;
            return;
        }
        apply();
    }

    // ------------------------------------------------------------ the sketch, with the mouse and Alt+arrows

    // Text of a token once moved: the name it resolves to (its title, view or id kept), else what was typed; its width
    // belongs to the column (lineOf)
    function tokenText(t) {
        const r = resolved[t.i];
        if (!r || r.kind === "none" || t.bad)
            return t.raw.replace(/\s*\d{1,3}\s*%$/, "");
        return r.name + (t.title !== null ? ':"' + t.title + '"' : "") + (t.view ? ":" + t.view : "") + (t.id !== null ? "#" + t.id : "");
    }
    // A line from columns of tokens: " / " or " + " (tabbed) between rows, " | " between columns, a column's width after
    // its first token
    function lineOf(cols, tabbed, given) {
        return cols.map((c, k) => c.map((t, j) => tokenText(t) + (j === 0 && given[k] !== null && given[k] !== undefined ? " " + given[k] + "%" : ""))
                .join(tabbed[k] ? " + " : " / ")).join(" | ");
    }
    // Left edge of each column in a sketch w wide, from the widths (scaled down when they add up to more than the screen)
    function edges(w, gap) {
        const n = parsed.columns.length, total = Math.max(100, widths.reduce((a, b) => a + b, 0));
        const room = w - (n - 1) * gap, out = [];
        let x = 0;
        for (let k = 0; k < n; k++) {
            const cw = room * widths[k] / total;
            out.push({ x: x, w: cw });
            x += cw + gap;
        }
        return out;
    }
    // Where a tile dropped at (x, y) of a sketch w × h goes: { col, row, newCol } (newCol: a new column at index col,
    // else row = the place in column col). The outer quarters of a column make a new column, the middle stacks.
    function dropAt(x, y, w, h, gap) {
        const cols = parsed.columns, n = cols.length;
        if (n === 0)
            return null;
        const e = edges(w, gap);
        let c = 0;
        while (c < n - 1 && x > e[c].x + e[c].w + gap / 2)
            c++;
        const cw = e[c].w, rx = x - e[c].x;
        if (rx < cw / 4)
            return { col: c, row: 0, newCol: true };
        if (rx > cw * 3 / 4)
            return { col: c + 1, row: 0, newCol: true };
        const m = cols[c].length, rh = (h - (m - 1) * gap) / m;
        return { col: c, row: Math.max(0, Math.min(m, Math.floor((y + (rh + gap) / 2) / (rh + gap)))), newCol: false };
    }
    // Move token i to a drop place: the line is written again, each window keeps the match it had, each column its width
    // and its tabs
    function moveToken(i, d) {
        const t = parsed.tokens[i];
        if (!t || !d || savedRef)
            return;
        const cols = parsed.columns.map(c => c.slice());
        const meta = parsed.columns.map((c, k) => ({ tabbed: parsed.tabbed[k], width: parsed.given[k] }));
        cols[t.col][t.row] = null;
        if (d.newCol) {
            cols.splice(d.col, 0, [t]);
            meta.splice(d.col, 0, { tabbed: false, width: null });
        } else
            cols[d.col].splice(d.row, 0, t);
        const kept = cols.map(c => c.filter(x => x !== null));
        const out = kept.filter(c => c.length > 0), outMeta = meta.filter((m, k) => kept[k].length > 0);
        const next = {};
        let k = 0;
        for (const c of out)
            for (const x of c) {
                const r = resolved[x.i];
                if (r && r.kind !== "none")
                    next[k] = { raw: r.name, key: keyOf(r) };
                k++;
            }
        const line = lineOf(out, outMeta.map(m => m.tabbed), outMeta.map(m => m.width));
        choices = next;
        setText(line);
        accepted = true;
    }
    // Alt+→ / Alt+←: the column of the name under the cursor (the last one when none) 10 % wider or narrower, between 10
    // and 90 %
    function widen(d) {
        const n = parsed.columns.length;
        if (n === 0 || savedRef)
            return;
        const c = active >= 0 ? parsed.tokens[active].col : n - 1;
        const w = Math.max(10, Math.min(90, Math.round(widths[c] / 5) * 5 + 10 * d));
        const given = parsed.given.slice();
        given[c] = w;
        const keep = Object.assign({}, choices);
        const at = active >= 0 ? active : -1;
        const line = lineOf(parsed.columns, parsed.tabbed, given);
        const next = {};
        parsed.tokens.forEach((t, k) => {
            const r = resolved[t.i];
            if (r && r.kind !== "none")
                next[k] = { raw: r.name, key: keyOf(r) };
        });
        choices = next;
        setText(line);
        // The cursor stays on that column: the end of its first name
        const p = parse(line);
        const first = p.columns[c]?.[0];
        if (first) {
            cursor = first.end;
            reset();
        }
        accepted = true;
    }
    // A click on a tile: the cursor goes to that name
    function focusToken(i) {
        const t = parsed.tokens[i];
        if (!t || savedRef)
            return;
        untouched = false;
        cursor = t.end;
        accepted = true;
        reset();
    }
    // Tab: the next match of the active token (Shift+Tab: the previous one): a window, a new one, or a view
    function cycle(d) {
        const m0 = active >= 0 ? matches : null;
        if (m0 && m0.views) {
            choose((m0.at + d + m0.list.length) % m0.list.length);
            accepted = false;
            return;
        }
        if (active < 0)
            return;
        const t = parsed.tokens[active], r = resolved[active];
        if (!r || r.list.length < 2)
            return;
        const at = Math.max(0, r.list.findIndex(c => keyOf(c) === keyOf(r)));
        const next = Object.assign({}, choices);
        next[active] = { raw: t.name, key: keyOf(r.list[(at + d + r.list.length) % r.list.length]) };
        choices = next;
        untouched = false;
        accepted = false;
    }

    // ------------------------------------------------------------ applying

    // What fili-arrange receives: windows by name and id, applications by their exact name, views, widths and tabs; null
    // with a message when an item names nothing. ids: false for the line a name keeps (applications, not windows)
    function submitText(ids) {
        if (parsed.tokens.length === 0)
            return null;
        const cols = [];
        for (let k = 0; k < parsed.columns.length; k++) {
            const items = [];
            for (const t of parsed.columns[k]) {
                const r = resolved[t.i];
                if (!r || r.kind === "none" || t.bad) {
                    error = FiliI18n.tr("Nothing is called “%1”", t.name);
                    return null;
                }
                if (t.view && !r.view) {
                    error = FiliI18n.tr("%1 has no view “%2”", r.name, t.view);
                    return null;
                }
                const name = r.name.replace(/[|/+:#"]/g, " ");
                items.push((r.kind === "window" || ids === false ? name : r.name) + (t.view && r.view ? ":" + r.view.name : "")
                    + (r.kind === "window" && ids !== false ? "#" + r.id : "") + (items.length === 0 && parsed.given[k] !== null ? " " + parsed.given[k] + "%" : ""));
            }
            cols.push(items.join(parsed.tabbed[k] ? " + " : " / "));
        }
        return cols.join(" | ");
    }
    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }
    function apply() {
        if (listing && pick >= 0)
            return run(rows[pick].layout);
        if (savedRef)
            return run(savedRef.layout);
        if (text.trim().startsWith("@")) {
            error = FiliI18n.tr("No layout is saved as “%1”", text.trim().slice(1).trim());
            return;
        }
        if (untouched)
            return close();
        const s = submitText(true);
        if (s !== null)
            run(s);
    }
    function run(line) {
        close();
        FiliTheme.run(FiliTheme.bin + "/fili-arrange -- " + shq(line));
    }
    function undo() {
        if (!canUndo)
            return;
        close();
        FiliTheme.run(FiliTheme.bin + "/fili-arrange --undo");
    }
    function move(d) {
        if (rows.length === 0)
            return;
        pick = Math.max(-1, Math.min(rows.length - 1, pick + d));
    }
    // Ctrl+S: ask a name for the line (a valid line only)
    function startNaming() {
        if (savedRef || text.trim() === "" || text.trim().startsWith("@"))
            return;
        if (submitText(false) === null)
            return;
        naming = true;
    }
    // The name typed: the line kept under it (applications by name, so it outlives the windows), shown at once in the list
    function saveAs(name) {
        const n = String(name ?? "").trim();
        if (!/^[^|/+:#"@→↓\s][^|/+:#"@→↓]{0,29}$/.test(n)) {
            error = FiliI18n.tr("A name has 1 to 30 characters, without | / + : # @ or quotes");
            return false;
        }
        const line = submitText(false);
        if (line === null)
            return false;
        FiliTheme.run(FiliTheme.bin + "/fili-arrange --save " + shq(n) + " -- " + shq(line));
        saved = saved.filter(s => fold(s.name) !== fold(n)).concat([{ name: n, layout: line }]).sort((a, b) => fold(a.name).localeCompare(fold(b.name)));
        naming = false;
        error = "";
        notice = FiliI18n.tr("Saved as “%1”: type @%1 to apply it", n);
        reset();
        return true;
    }

    // ------------------------------------------------------------ opening

    // Answer of fili-arrange --state
    function load(data) {
        current = data?.current ?? "";
        windows = data?.windows ?? [];
        apps = data?.apps ?? [];
        history = (data?.history ?? []).filter(h => h !== current);
        saved = data?.saved ?? [];
        canUndo = !!data?.undo;
        loaded = true;
        text = current;
        cursor = current.length;
        untouched = true;
        pick = -1;
        choices = ({});
        error = "";
        notice = "";
        naming = false;
        reset();
    }
    function toggle() {
        if (open)
            return close();
        FiliShell.popupOpened("arrange");
        FiliTooltip.hide();
        loaded = false;
        text = "";
        cursor = 0;
        untouched = true;
        naming = false;
        open = true;
        if (!FiliTheme.testing)
            read.running = true;
    }
    function close() {
        open = false;
        naming = false;
        read.running = false;
    }

    Process {
        id: read
        command: [FiliTheme.bin + "/fili-arrange", "--state"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!ar.open)
                    return;
                try {
                    ar.load(JSON.parse(text));
                } catch (e) {
                    ar.load({});
                }
            }
        }
    }
    Connections {
        target: FiliShell
        function onPopupOpened(who) {
            if (who !== "arrange")
                ar.close();
        }
    }

    // Keyboard key as a label (help in the footer), as in the fili-launcher
    component KeyCap: Rectangle {
        property alias text: capText.text
        implicitWidth: capText.implicitWidth + 12
        implicitHeight: 20
        radius: FiliTheme.radiusControl
        color: FiliTheme.nuit2
        border { width: 1; color: FiliTheme.nuit4 }
        Text {
            id: capText
            anchors.centerIn: parent
            color: FiliTheme.brume2
            font { family: FiliTheme.mono; pixelSize: FiliTheme.sizeSmall }
        }
    }
    component Help: RowLayout {
        property alias key: cap.text
        property alias label: what.text
        spacing: FiliTheme.space1
        KeyCap { id: cap }
        Text {
            id: what
            color: FiliTheme.ardoise
            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
        }
    }

    PanelWindow {
        id: win
        visible: ar.open && !FiliTheme.testing
        screen: Quickshell.screens.find(s => s.name === ar.output) ?? Quickshell.screens[0] ?? null
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "fili-arrange"
        WlrLayershell.keyboardFocus: ar.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        // Deep night at 35 %, blurred by niri (layer-rule, as the fili-launcher)
        color: FiliTheme.alpha(FiliTheme.nuitProfond, 0.35)

        // niri's shortcuts held back while it is open (Mod+arrows would move the windows behind it)
        ShortcutInhibitor {
            window: win
            enabled: ar.open
        }

        MouseArea {
            anchors.fill: parent
            onClicked: ar.close()
        }

        Rectangle {
            id: box
            readonly property int pad: 18
            width: Math.min(win.width - 64, 720)
            height: column.implicitHeight + 2 * pad
            x: (win.width - width) / 2
            y: Math.round(win.height * 0.2)
            color: FiliTheme.alpha(FiliTheme.nuit, 0.94)
            radius: FiliTheme.radiusWindow
            border { width: 1; color: FiliTheme.nuit4 }
            FiliCardDecor {}
            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: column
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: box.pad }
                spacing: FiliTheme.space3

                Text {
                    text: FiliI18n.tr("Layout").toUpperCase()
                    color: FiliTheme.ardoise
                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall; weight: FiliTheme.weightAccent; letterSpacing: 1.6 }
                }

                // The line
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: FiliTheme.radiusWindow
                    color: FiliTheme.nuit2
                    border { width: 1; color: ar.error ? FiliTheme.cendre : input.activeFocus ? FiliTheme.nuit4 : "transparent" }
                    TextInput {
                        id: input
                        objectName: "arrange-input"
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: FiliTheme.space3; rightMargin: FiliTheme.space3 }
                        focus: ar.open && !ar.naming
                        color: FiliTheme.brume
                        selectionColor: FiliTheme.nuit3
                        selectedTextColor: FiliTheme.brume
                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeTitle + 2; weight: Font.Light }
                        clip: true
                        // The logic owns the text: typed changes go to it, its changes come back here
                        onTextEdited: ar.setText(text, cursorPosition)
                        onCursorPositionChanged: ar.cursor = cursorPosition
                        Connections {
                            target: ar
                            function onReset() {
                                if (input.text !== ar.text)
                                    input.text = ar.text;
                                input.cursorPosition = ar.cursor;
                                if (!ar.naming)
                                    input.forceActiveFocus();
                            }
                        }
                        // Grey rest of the name, right after the cursor
                        Text {
                            x: input.cursorRectangle.x + 1
                            width: Math.max(0, input.width - x)
                            elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                            visible: ar.ghost !== ""
                            text: ar.ghost
                            textFormat: Text.PlainText
                            color: FiliTheme.ardoise
                            font: input.font
                        }
                        Text {
                            visible: input.text === ""
                            width: input.width
                            elide: Text.ElideRight
                            text: ar.loaded ? FiliI18n.tr("Applications, → to the right, ↓ below") : "…"
                            color: FiliTheme.ardoise
                            font: input.font
                        }
                        Keys.onPressed: k => {
                            const ctrl = k.modifiers & Qt.ControlModifier;
                            const atEnd = input.cursorPosition === input.text.length && input.selectedText === "";
                            if (k.key === Qt.Key_Escape)
                                ar.close();
                            else if (k.key === Qt.Key_Return || k.key === Qt.Key_Enter)
                                ar.enter();
                            else if (ctrl && k.key === Qt.Key_Z)
                                ar.undo();
                            else if (ctrl && k.key === Qt.Key_S)
                                ar.startNaming();
                            else if ((k.modifiers & Qt.AltModifier) && (k.key === Qt.Key_Left || k.key === Qt.Key_Right))
                                ar.widen(k.key === Qt.Key_Right ? 1 : -1);
                            else if (ar.untouched && k.key === Qt.Key_Backspace && input.selectedText === "")
                                ar.setText("", 0);
                            else if (ar.listing && (k.key === Qt.Key_Down || k.key === Qt.Key_Up))
                                ar.move(k.key === Qt.Key_Down ? 1 : -1);
                            else if (k.key === Qt.Key_Right && atEnd)
                                ar.separate("|");
                            else if (k.key === Qt.Key_Down && atEnd)
                                ar.separate("/");
                            else if (k.text === "|" || k.text === "→")
                                ar.separate("|");
                            else if (k.text === "/" || k.text === "↓")
                                ar.separate("/");
                            else if (k.text === "+")
                                ar.separate("+");
                            else if (ar.untouched && k.text === "@")
                                ar.setText("@");
                            else if (k.key === Qt.Key_Tab)
                                ar.cycle(1);
                            else if (k.key === Qt.Key_Backtab)
                                ar.cycle(-1);
                            else if (ar.untouched && atEnd && /^[^\s|/+:"#@]$/.test(k.text) && !ctrl) {
                                // A name typed after the windows on screen: a new column on their right
                                ar.separate("|");
                                return;
                            } else
                                return;
                            k.accepted = true;
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: ar.error !== ""
                    text: ar.error
                    elide: Text.ElideRight
                    color: FiliTheme.cendre
                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                }
                Text {
                    Layout.fillWidth: true
                    visible: ar.notice !== "" && ar.error === ""
                    text: ar.notice
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: FiliTheme.ardoise
                    font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                }

                // Ctrl+S: the name the line is kept under (Enter saves, Escape goes back to the line)
                RowLayout {
                    Layout.fillWidth: true
                    visible: ar.naming
                    spacing: FiliTheme.space2
                    Text {
                        text: FiliI18n.tr("Save as")
                        color: FiliTheme.brume2
                        font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        radius: FiliTheme.radiusControl
                        color: FiliTheme.nuit2
                        border { width: 1; color: FiliTheme.nuit4 }
                        TextInput {
                            id: nameInput
                            objectName: "arrange-name"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space2 }
                            color: FiliTheme.brume
                            selectionColor: FiliTheme.nuit3
                            selectedTextColor: FiliTheme.brume
                            maximumLength: 30
                            clip: true
                            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                            Connections {
                                target: ar
                                function onNamingChanged() {
                                    if (ar.naming) {
                                        nameInput.text = "";
                                        nameInput.forceActiveFocus();
                                    } else
                                        input.forceActiveFocus();
                                }
                            }
                            Keys.onPressed: k => {
                                if (k.key === Qt.Key_Escape)
                                    ar.naming = false;
                                else if (k.key === Qt.Key_Return || k.key === Qt.Key_Enter)
                                    ar.saveAs(nameInput.text);
                                else
                                    return;
                                k.accepted = true;
                            }
                        }
                    }
                }

                // Saved layouts, then the recent ones ranked for now (empty line)

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: ar.listing
                    spacing: 0
                    Repeater {
                        model: ar.listing ? ar.rows : []
                        delegate: ColumnLayout {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool sel: index === ar.pick
                            readonly property bool isSaved: modelData.name !== ""
                            readonly property bool first: index === 0 || (ar.rows[index - 1].name !== "") !== isSaved
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                visible: row.first
                                text: (row.isSaved ? FiliI18n.tr("Saved") : FiliI18n.tr("Recent")).toUpperCase()
                                color: FiliTheme.ardoise
                                Layout.topMargin: row.index > 0 ? FiliTheme.space2 : 0
                                Layout.bottomMargin: FiliTheme.space1
                                font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall; weight: FiliTheme.weightAccent; letterSpacing: 1.6 }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 32
                                radius: FiliTheme.radiusControl
                                color: row.sel ? FiliTheme.nuit3 : hover.containsMouse ? FiliTheme.alpha(FiliTheme.nuit3, 0.5) : "transparent"
                                Rectangle {
                                    visible: row.sel
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    width: 3
                                    height: 18
                                    radius: FiliTheme.radiusMark
                                    color: FiliTheme.voile
                                }
                                Text {
                                    id: rname
                                    visible: row.isSaved
                                    anchors { left: parent.left; leftMargin: FiliTheme.space3; verticalCenter: parent.verticalCenter }
                                    width: row.isSaved ? Math.min(Math.ceil(rnameSize.advanceWidth) + 1, parent.width * 0.35) : 0
                                    text: "@" + row.modelData.name
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: row.sel ? FiliTheme.brume : FiliTheme.brume2
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                }
                                Text {
                                    anchors { left: rname.right; right: parent.right; verticalCenter: parent.verticalCenter
                                        leftMargin: row.isSaved ? FiliTheme.space2 : 0; rightMargin: FiliTheme.space3 }
                                    text: row.modelData.layout
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: row.isSaved ? FiliTheme.ardoise : row.sel ? FiliTheme.brume : FiliTheme.brume2
                                    font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                }
                                TextMetrics {
                                    id: rnameSize
                                    text: rname.text
                                    font: rname.font
                                }
                                MouseArea {
                                    id: hover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: ar.run(row.modelData.layout)
                                }
                            }
                        }
                    }
                }

                // Every match of the name being typed: Tab / Shift+Tab or a click choose
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: ar.matches !== null && !ar.listing
                    spacing: 0
                    Repeater {
                        model: ar.matches ? ar.matches.list.slice(0, 8) : []
                        delegate: Rectangle {
                            id: mrow
                            required property var modelData
                            required property int index
                            readonly property bool sel: index === ar.matches?.at
                            Layout.fillWidth: true
                            implicitHeight: 32
                            radius: FiliTheme.radiusControl
                            color: sel ? FiliTheme.nuit3 : mhover.containsMouse ? FiliTheme.alpha(FiliTheme.nuit3, 0.5) : "transparent"
                            Rectangle {
                                visible: mrow.sel
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 3
                                height: 18
                                radius: FiliTheme.radiusMark
                                color: FiliTheme.voile
                            }
                            Image {
                                id: micon
                                anchors { left: parent.left; leftMargin: FiliTheme.space3; verticalCenter: parent.verticalCenter }
                                width: 18
                                height: 18
                                sourceSize: Qt.size(18, 18)
                                source: FiliTheme.icon(mrow.modelData.icon ?? "")
                            }
                            Text {
                                id: mname
                                anchors { left: micon.right; leftMargin: FiliTheme.space2; verticalCenter: parent.verticalCenter }
                                width: Math.min(implicitWidth, parent.width * 0.4)
                                text: mrow.modelData.name
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: mrow.sel ? FiliTheme.brume : FiliTheme.brume2
                                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                            }
                            Text {
                                anchors { left: mname.right; right: parent.right; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space3; verticalCenter: parent.verticalCenter }
                                text: mrow.modelData.kind === "view" ? mrow.modelData.label
                                    : mrow.modelData.kind === "app" ? "＋ " + FiliI18n.tr("New window")
                                    : (mrow.modelData.minimized ? FiliI18n.tr("Minimized") + "  ·  " : "") + mrow.modelData.title
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: FiliTheme.ardoise
                                font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                            }
                            MouseArea {
                                id: mhover
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: ar.choose(mrow.index)
                            }
                        }
                    }
                }

                // Sketch of the layout: one box per column, its windows stacked
                Item {
                    id: sketch
                    objectName: "arrange-sketch"
                    Layout.fillWidth: true
                    implicitHeight: 200
                    visible: !ar.listing && ar.parsed.columns.length > 0
                    readonly property int gap: FiliTheme.space1
                    // Drag of a tile: the token moved and where it would go
                    property int from: -1
                    property var hint: null
                    // Left edge and width of each column, from the widths of the line
                    readonly property var cols: ar.edges(width, gap)
                    // Where the dragged tile goes: a bar between columns, or between the tiles of a column
                    Rectangle {
                        z: 2
                        visible: sketch.hint !== null
                        color: FiliTheme.voile
                        radius: FiliTheme.radiusMark
                        readonly property var e: sketch.hint ? sketch.cols[Math.min(sketch.hint.col, sketch.cols.length - 1)] ?? null : null
                        readonly property int m: sketch.hint && !sketch.hint.newCol ? ar.parsed.columns[sketch.hint.col]?.length ?? 1 : 1
                        readonly property real rh: (sketch.height - (m - 1) * sketch.gap) / m
                        x: !e ? 0 : sketch.hint.newCol ? Math.max(0, Math.min(sketch.width - 3, sketch.hint.col >= sketch.cols.length ? e.x + e.w + sketch.gap / 2 - 1.5
                            : e.x - sketch.gap / 2 - 1.5)) : e.x
                        y: !sketch.hint || sketch.hint.newCol ? 0 : Math.max(0, Math.min(sketch.height - 3, sketch.hint.row * (rh + sketch.gap) - sketch.gap / 2 - 1.5))
                        width: e && !sketch.hint.newCol ? e.w : 3
                        height: sketch.hint && !sketch.hint.newCol ? 3 : sketch.height
                    }
                    Repeater {
                        model: ar.parsed.columns
                        delegate: Column {
                            id: colItem
                            required property var modelData
                            required property int index
                            readonly property bool tabbed: ar.parsed.tabbed[index] ?? false
                            readonly property var given: ar.parsed.given[index] ?? null
                            // A tabbed column shows one window (the one under the cursor, else the first), the others as tabs
                            readonly property int shown: tabbed ? Math.max(0, modelData.findIndex(t => t.i === ar.active)) : -1
                            readonly property int strip: 28
                            x: sketch.cols[index]?.x ?? 0
                            width: sketch.cols[index]?.w ?? 0
                            height: sketch.height
                            spacing: sketch.gap
                            Repeater {
                                model: colItem.modelData
                                delegate: Rectangle {
                                    id: tile
                                    required property var modelData
                                    required property int index
                                    readonly property int idx: modelData.i
                                    readonly property var res: ar.resolved[idx] ?? { kind: "none", name: modelData.name }
                                    readonly property bool none: res.kind === "none"
                                    // A view typed that the application does not declare
                                    readonly property bool badView: !none && !!modelData.view && !res.view
                                    readonly property bool here: idx === ar.active && !ar.untouched
                                    // A tab not shown: a strip with its name
                                    readonly property bool tab: colItem.tabbed && index !== colItem.shown
                                    readonly property int n: colItem.modelData.length
                                    width: colItem.width
                                    height: colItem.tabbed ? (tab ? colItem.strip : colItem.height - (n - 1) * (colItem.strip + sketch.gap))
                                        : (colItem.height - (n - 1) * sketch.gap) / n
                                    radius: FiliTheme.radiusControl
                                    color: tile.here ? FiliTheme.nuit3 : FiliTheme.nuit2
                                    opacity: sketch.from === tile.idx ? 0.4 : 1
                                    border { width: 1; color: tile.none || tile.badView ? FiliTheme.cendre : tile.here ? FiliTheme.voile : FiliTheme.nuit4 }
                                    clip: true
                                    Text {
                                        visible: tile.tab
                                        anchors { fill: parent; leftMargin: FiliTheme.space2; rightMargin: FiliTheme.space2 }
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                        text: tile.res.name
                                        color: tile.none ? FiliTheme.cendre : FiliTheme.brume2
                                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                    }
                                    Column {
                                        visible: !tile.tab
                                        anchors.centerIn: parent
                                        width: parent.width - 2 * FiliTheme.space2
                                        spacing: FiliTheme.space1
                                        Image {
                                            id: icon
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            readonly property int side: tile.height >= 96 ? 32 : 20
                                            width: side
                                            height: side
                                            sourceSize: Qt.size(side, side)
                                            source: tile.none ? "" : FiliTheme.icon(tile.res.icon ?? "")
                                            visible: status === Image.Ready
                                        }
                                        Text {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                            text: tile.res.name
                                            color: tile.none ? FiliTheme.cendre : FiliTheme.brume
                                            font { family: FiliTheme.font; pixelSize: FiliTheme.size }
                                        }
                                        // Which window, or what will happen: a word, not only a colour
                                        Text {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                            visible: text !== "" && tile.height >= 64
                                            text: tile.none ? FiliI18n.tr("Unknown") : tile.badView ? FiliI18n.tr("No view “%1”", tile.modelData.view)
                                                : tile.modelData.view && tile.res.view ? tile.res.view.label
                                                : tile.res.kind === "app" ? "＋ " + FiliI18n.tr("Will open")
                                                : tile.res.minimized ? FiliI18n.tr("Minimized") : (tile.res.title !== tile.res.name ? tile.res.title : "")
                                            color: tile.none || tile.badView ? FiliTheme.cendre : FiliTheme.ardoise
                                            font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                        }
                                    }
                                    // Width typed for the column, on its first tile
                                    Text {
                                        visible: tile.index === 0 && colItem.given !== null && tile.height >= 40
                                        anchors { right: parent.right; top: parent.top; margins: FiliTheme.space1 }
                                        text: colItem.given + " %"
                                        color: FiliTheme.ardoise
                                        font { family: FiliTheme.font; pixelSize: FiliTheme.sizeSmall }
                                    }
                                    // Drag to rearrange (the line is written again), click to edit that name
                                    MouseArea {
                                        anchors.fill: parent
                                        property point start
                                        cursorShape: ar.savedRef ? Qt.ArrowCursor : sketch.from === tile.idx ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        preventStealing: true
                                        onPressed: m => start = Qt.point(m.x, m.y)
                                        onPositionChanged: m => {
                                            if (ar.savedRef || (sketch.from < 0 && Math.abs(m.x - start.x) + Math.abs(m.y - start.y) < 6))
                                                return;
                                            sketch.from = tile.idx;
                                            const p = mapToItem(sketch, m.x, m.y);
                                            sketch.hint = ar.dropAt(p.x, p.y, sketch.width, sketch.height, sketch.gap);
                                        }
                                        onReleased: {
                                            if (sketch.from === tile.idx)
                                                ar.moveToken(tile.idx, sketch.hint);
                                            else
                                                ar.focusToken(tile.idx);
                                            sketch.from = -1;
                                            sketch.hint = null;
                                        }
                                        onCanceled: {
                                            sketch.from = -1;
                                            sketch.hint = null;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Keys
                Flow {
                    Layout.fillWidth: true
                    spacing: FiliTheme.space3
                    Help { key: "→"; label: FiliI18n.tr("right") }
                    Help { key: "↓"; label: FiliI18n.tr("below") }
                    Help { key: "+"; label: FiliI18n.tr("tab") }
                    Help { key: "Tab"; label: FiliI18n.tr("other window") }
                    Help { key: ":"; label: FiliI18n.tr("view") }
                    Help { key: "Alt+← →"; label: FiliI18n.tr("width") }
                    Help { key: "↵"; label: FiliI18n.tr("apply") }
                    Help { key: "Ctrl+S"; label: FiliI18n.tr("save") }
                    Help { visible: ar.canUndo; key: "Ctrl+Z"; label: FiliI18n.tr("undo the last one") }
                    Help { key: "Esc"; label: FiliI18n.tr("close") }
                }
            }
        }
    }
}
