"""Agenda: calendars and events around today."""
import datetime as dt
from data.a_story import TODAY, OPENING

def build(home, root, IN):
    base = home / ".local/share/filigrane/calendar"; mon = TODAY - dt.timedelta(days=TODAY.weekday()); n = [0]
    cals = {"northlight": ("Northlight", "voile"), "personal": ("Personal", "sauge"), "studio": ("Studio", "sable"), "family": ("Family", "brume")}
    for slug, (name, color) in cals.items():
        (base / slug).mkdir(parents=True, exist_ok=True); (base / slug / "calendar.conf").write_text(f"name = {name}\ncolor = {color}\nhidden = false\n")
    def ev(cal, day, start, length, title, place="", note="", rule=""):
        n[0] += 1; uid = f"demo-{n[0]:03d}"
        if start is None: when = f"DTSTART;VALUE=DATE:{day:%Y%m%d}\r\nDTEND;VALUE=DATE:{day + dt.timedelta(days=length):%Y%m%d}"
        else:
            s = dt.datetime.combine(day, dt.time(int(start), round(start % 1 * 60))); when = f"DTSTART;TZID=Europe/Paris:{s:%Y%m%dT%H%M%S}\r\nDTEND;TZID=Europe/Paris:{s + dt.timedelta(hours=length):%Y%m%dT%H%M%S}"
        extra = "".join(f"\r\n{k}:{v}" for k, v in (("LOCATION", place.replace(",", "\\,")), ("DESCRIPTION", note), ("RRULE", rule)) if v)
        (base / cal / f"{uid}.ics").write_text(f"BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Filigrane//Demo//EN\r\nBEGIN:VEVENT\r\nUID:{uid}\r\nDTSTAMP:{TODAY:%Y%m%d}T080000Z\r\n{when}\r\nSUMMARY:{title}{extra}\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n", newline="")
    D = dt.timedelta
    for w in (-2, -1, 0, 1, 2):
        m = mon + D(weeks=w)
        ev("studio", m, 9.5, .5, "Weekly planning"); ev("studio", m + D(1), 14, 2, "Darkroom"); ev("personal", m + D(1), 18.5, 1, "Climbing"); ev("personal", m + D(3), 12.5, 1, "Lunch with Priya", "Harbour Cafe")
        ev("studio", m + D(2), 10, 1.5, "Print review", "Fjord Print"); ev("family", m + D(6), 11, 2, "Sunday market"); ev("studio", m + D(3), 15, 1.5, "Retouching"); ev("personal", m + D(4), 8, 1, "Swim")
    ev("northlight", TODAY, 14, 1, "Poster proofs", "Fjord Print"); ev("northlight", TODAY, 18, 1, "Sound test", "Harbour Hall")
    ev("northlight", TODAY + D(1), 10, 3, "Hanging the prints", "Harbour Hall"); ev("northlight", TODAY + D(2), 11, 1, "Call with Lisbon", note="https://meet.example/northlight")
    ev("northlight", TODAY + D(3), 16, 1.5, "Press preview", "Harbour Hall"); ev("northlight", OPENING, 17, 1, "Sound and light check", "Harbour Hall"); ev("northlight", OPENING, 18.5, 3, "Northlight opening night", "Harbour Hall, Quay 3")
    ev("northlight", OPENING + D(1), None, 14, "Northlight, open to the public"); ev("family", OPENING, None, 3, "Leo visits"); ev("studio", mon + D(8), None, 3, "Scouting trip, Skerry Point")
