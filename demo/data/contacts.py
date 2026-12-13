"""Rolodex: the address book, imported by setup.sh (Rolodex writes its own folder)."""
from data.a_story import PEOPLE
import base64

def build(home, root, IN):
    d = home / ".local/share/demo/contacts"; d.mkdir(parents=True, exist_ok=True)
    more = [("ada", "Ada Voss", "ada@signalred.example", "+44 20 7946 0175", "Signal Red", "1990-03-03", None), ("henrik", "Henrik Dahl", "henrik@skerrypoint.example", "+47 21 55 01 40", "Skerry Point Lighthouse", "1958-10-19", None),
            ("mei", "Mei Tanaka", "mei@papertrail.example", "+81 3 5555 0122", "Paper Trail", "1987-05-21", None), ("oscar", "Oscar Lind", "oscar@quaymovers.example", "+47 21 55 01 77", "Quay Movers", "1982-07-09", None),
            ("noah2", "Noah B.", "noah@northlight.example", "+44 20 7946 0101", "", "", None), ("ruth", "Ruth Calder", "ruth@harbourhall.example", "+44 20 7946 0199", "Harbour Hall", "1971-12-01", None), ("vera", "Vera Novak", "vera@novak.example", "+420 555 010 203", "", "1994-02-27", None)]
    for i, name, mail, tel, org, bday, portrait in [*PEOPLE, *more]:
        first, _, last = name.partition(" "); v = ["BEGIN:VCARD", "VERSION:3.0", f"UID:demo-{i}", f"FN:{name}", f"N:{last};{first};;;", f"EMAIL;TYPE=WORK:{mail}", f"TEL;TYPE=CELL:{tel}"]
        if org: v.append(f"ORG:{org}")
        if bday: v.append(f"BDAY:{bday}")
        if i == "elin": v.append("NOTE:Prints the whole series. Prefers a call before noon.")
        if portrait: v.append("PHOTO;ENCODING=b;TYPE=PNG:" + base64.b64encode((home / f".local/share/demo/faces/{i}.png").read_bytes()).decode())
        (d / f"demo-{i}.vcf").write_text("\r\n".join(v + ["END:VCARD", ""]), newline="")
