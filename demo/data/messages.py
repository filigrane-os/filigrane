"""Conversations: two accounts, people and groups (read by services/im-connector)."""
import json, time
from data.a_story import PEOPLE, BY

def build(home, root, IN):
    n = lambda *ids: [dict(id=i, name=BY[i][1]) for i in ids]
    d = 1440
    wa = [dict(id="studio", kind="group", title="Northlight crew", pinned=True, unread=2, reactions=[(3, "❤️"), (5, "👍")], messages=[
            ("priya", 190, "The frames have arrived, all ten in one piece."), ("marc", 184, "I kept the ash light, as we said. It suits the dusk prints."),
            ("me", 170, "They are beautiful, Marc. Thank you."), ("noah", 120, "Lights are booked: 14 spots, warm white."),
            ("me", 96, "Perfect. We hang the prints tomorrow at 10, coffee is on me."), ("tom", 60, "I bring the projector and the final cut of the film."),
            ("priya", 9, "Can we test the sound tonight?"), ("noah", 4, "Yes, after six. I have the keys.")]),
          dict(id="elin", kind="direct", title=BY["elin"][1], messages=[("elin", 300, "Good morning! The poster proofs are ready."), ("me", 290, "Already? You are fast."),
            ("elin", 285, "The deep blue took three tries, but it is the right one now."), ("me", 40, "I look at it this afternoon and write to you.")]),
          dict(id="leo", kind="direct", title=BY["leo"][1], unread=1, messages=[("leo", 2 * d, "Mum asks if she can bring a friend on Friday"), ("me", 2 * d - 20, "Of course, the more the better"), ("leo", 25, "Train booked, I arrive at 16:40 🙂")]),
          dict(id="tom", kind="direct", title=BY["tom"][1], messages=[("tom", d + 60, "New export is in the shared folder, 14 seconds."), ("me", d + 30, "The swell at the end is perfect.")]),
          dict(id="ines", kind="direct", title=BY["ines"][1], messages=[("ines", 3 * d, "We would love to show Northlight in Lisbon next spring."), ("me", 3 * d - 45, "That would be wonderful. Shall we talk next week?"), ("ines", 3 * d - 60, "Tuesday, 11:00?")])]
    gm = [dict(id="sana", kind="direct", title=BY["sana"][1], unread=1, messages=[("me", 400, "Hello Sana, the press pictures are on their way."), ("sana", 35, "Got them, thank you! The article is out on Thursday.")]),
          dict(id="marc", kind="direct", title=BY["marc"][1], messages=[("marc", d, "I can be there at nine with the ladder."), ("me", d - 12, "Nine is great.")])]
    f = home / ".local/share/demo/im.json"; f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(json.dumps({"whatsapp": dict(name="WhatsApp", now=int(time.time() * 1000), people=n("priya", "marc", "noah", "tom", "elin", "leo", "ines"), chats=wa),
                             "gmessages": dict(name="Messages", now=int(time.time() * 1000), people=n("sana", "marc"), chats=gm)}))
