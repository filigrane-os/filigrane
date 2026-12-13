"""Facteur: the mailbox read by services/mail-server."""
import datetime as dt, email.utils
from email.message import EmailMessage
from data.a_story import BY, OPENING

ME = ("Camille Moreau", "camille@northlight.example")
day = f"{OPENING:%A} {OPENING.day} {OPENING:%B}"
HTML = '''<div style="font-family:sans-serif;color:#222;max-width:560px"><p>{}</p></div>'''

def build(home, root, IN):
    base = home / ".local/share/demo/mail"; now = dt.datetime.now(dt.timezone.utc); nums = {}
    def add(box, sender, subject, ago, text, flags="S", to=ME, attach=None, html=None, refs=None, mid=None):
        m = EmailMessage(); m["From"] = email.utils.formataddr(sender); m["To"] = email.utils.formataddr(to); m["Subject"] = subject
        m["Date"] = email.utils.format_datetime(now - dt.timedelta(minutes=ago)); m["Message-ID"] = mid or f"<{box}{ago}@demo.example>"
        if refs: m["In-Reply-To"] = m["References"] = refs
        m.set_content(text); m.add_alternative(html or HTML.format(text.replace("\n\n", "</p><p>").replace("\n", "<br>")), subtype="html")
        if attach: m.add_attachment(attach[1].read_bytes(), maintype=attach[2], subtype=attach[3], filename=attach[0])
        box_msgs.append((box, ago, flags, m))
    box_msgs = []; P = lambda i: (BY[i][1], BY[i][2]); doc = home / "Documents/Northlight"
    add("INBOX", P("elin"), "Poster proofs for Northlight", 18, f"Hello Camille,\n\nThe proofs are ready, you will find the brochure attached. I printed the deep blue three times to get the sky right, and I am very happy with this one.\n\nIf you approve it today, the sixty posters leave the workshop tomorrow morning, well before {day}.\n\nWarm regards,\nElin", "F", attach=("Northlight brochure.pdf", doc / "Northlight brochure.pdf", "application", "pdf"), mid="<proofs@demo.example>")
    add("INBOX", P("noah"), f"Opening night, {OPENING:%A} 18:30", 55, f"Hi all,\n\nHere is the plan for {day}:\n\n17:00  Sound and light check\n18:00  Doors for the press\n18:30  Opening\n19:15  Short film by Tom\n\n64 guests so far. See you there!\n\nNoah", "")
    add("INBOX", P("sana"), "Interview: three questions", 130, "Dear Camille,\n\nThank you for the pictures, our readers will love them. I have three short questions for the article:\n\n1. Why lighthouses?\n2. Which print was the hardest to make?\n3. What comes next?\n\nTwo lines each are enough.\n\nSana Haddad\nThe Coast Review", "")
    add("INBOX", P("tom"), "Final cut", 260, "The final cut is done. 14 seconds, one evening, one lighthouse.\n\nI kept your idea for the end: the beam comes back to the start, so it loops on the wall.\n\nTom", attach=("Final frame.jpg", home / "Pictures/Northlight/Dusk at Skerry Point.jpg", "image", "jpeg"))
    add("INBOX", P("priya"), "Captions, last version", 410, "The ten captions are in the shared folder. I shortened numbers 4 and 7.\n\nPriya", "SR")
    add("INBOX", P("ines"), "Northlight in Lisbon", 1500, "Dear Camille,\n\nThe Salt Museum would be honoured to welcome Northlight from March to May. We have a long room facing the river, with the evening light you need.\n\nCould we talk next week?\n\nInes", "SF")
    add("INBOX", P("marc"), "Invoice for the frames", 2900, "Hello,\n\nThe invoice for the ten ash frames is attached to the delivery. It was a pleasure.\n\nMarc")
    add("INBOX", ("Harbour Hall", "events@harbourhall.example"), "Your booking is confirmed", 4400, f"Harbour Hall, Quay 3\n\n{day}, from 14:00 to 23:00\nMain room, 14 spotlights, sound system\n\nThe keys are waiting for you at the desk.")
    add("INBOX", ("Harbour Cafe", "hello@harbourcafe.example"), "Drinks for 64", 5900, "All set for Friday: 64 glasses, elderflower and cider. We deliver at 17:30.")
    add("INBOX", P("leo"), "Photos from the weekend", 7300, "Look what I found on my phone. You never told me you climbed all 212 steps!\n\nLeo")
    for i, (s, a, t) in enumerate([("Re: Captions, last version", 380, "Perfect, thank you Priya. Number 7 is much better."), ("Press pictures", 1100, "Hello Sana, here are the pictures for the article."), ("Re: Northlight in Lisbon", 1400, "Dear Ines, what wonderful news. Tuesday at 11:00 suits me.")]):
        add("Sent", ME, s, a, t, to=P(["priya", "sana", "ines"][i]))
    add("Drafts", ME, "Re: Poster proofs for Northlight", 5, "Hello Elin,\n\nThe blue is exactly right. You can print.", to=P("elin"), refs="<proofs@demo.example>")
    add("Archive", P("elin"), "Paper samples", 12000, "The samples are on their way: cotton 300 g, and a smoother one to compare.")
    for box, ago, flags, m in sorted(box_msgs, key=lambda x: -x[1]):
        nums[box] = nums.get(box, 0) + 1; f = base / box / f"{nums[box]:04d}.{flags}.eml"; f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(m.as_bytes(policy=m.policy.clone(linesep="\r\n")))
