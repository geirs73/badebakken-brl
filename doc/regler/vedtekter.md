# Vedtekter — domenekunnskap og juridisk bakgrunn

## 1. Oversikt og rettslig status

`vedtekter` er de formelle vedtektene for Badebakken borettslag, forvaltet som én temporal XML-masterfil i [`src/static/vedtekter.xml`](../../src/static/vedtekter.xml) (`<regelsett type="vedtekter">`).

- **Loven går alltid foran:** Ufravikelige bestemmelser i burettslagslova går alltid foran vedtektsbestemmelser som strider mot loven. Selv om eldre vedtekter fra før 2005 ikke er formelt oppdatert, er det dagens lov som gjelder der det er motstrid.
- **Vedtaks- og flertallskrav:** Å vedta eller endre `vedtekter` krever forslag til generalforsamlingen og **to tredjedels (2/3) flertall**.
- **Tilknyttede retningslinjer (`retningslinjer`):** Retningslinjer som er referert i og formelt knyttet til vedtektene, har samme rettslige status og krever derfor også **2/3 flertall** på generalforsamlingen.

For å unngå misforståelser blant beboerne bør styret legge frem forslag til reviderte vedtekter for generalforsamlingen når lovendringer gjør eksisterende tekst utdatert.

---

## 2. Overgangen i 2005 (borettslagsloven 1960 → burettslagslova 2003)

Da den nye borettslagsloven (*burettslagslova*, lov 6. juni 2003 nr. 39) trådte i kraft **15. august 2005**, fikk borettslag **ett års frist** – til **15. august 2006** – til å tilpasse vedtektene til den nye loven.

Sentrale virkninger av overgangsregelen i burettslagslova `§ 14-11`:

- **Automatisk bortfall:** Alle vedtektsbestemmelser og avtaler som stred mot loven av 2003, falt automatisk bort senest ett år etter at loven trådte i kraft (15. august 2006).
- **Ingen formell tvang:** Borettslag hadde ingen lovpålagt plikt til å vedta helt nye vedtekter innen denne datoen, men eldre bestemmelser i strid med den nye loven ble ugyldige av seg selv.
- **Særregler og grunnbok:** Enkelte spesialbestemmelser i kapittel 14 (`§§ 14-2` til `14-10`) hadde egne overgangsfrister, og registreringen av borettslagsandeler i grunnboken trådte i kraft **1. juli 2006**.

---

## 3. Betydning for [`vedtekter.xml`](../../src/static/vedtekter.xml)

Overgangen forklarer hvorfor [`vedtekter.xml`](../../src/static/vedtekter.xml) er delt inn i to hovedversjoner (`<versjon>`):

- **`v1` (`<versjon nummer="1" dokument-id="v1">`)** — De opprinnelige vedtektene fra 1987, vedtatt under borettslagsloven av 1960.
- **`v2` (`<versjon nummer="2" dokument-id="v2" erstatter="v1">`)** — De nye vedtektene tilpasset burettslagslova av 2003, vedtatt på generalforsamling **11. april 2005**.

Som nevnt i `<beskrivelse>` på `v2`, revisjon `0`, ble `v2` vedtatt betinget fordi den nye loven ennå ikke hadde trådt i kraft (den ble foreløpig antatt å tre i kraft `2005-07-01`, mens faktisk ikrafttredelse ble **`2005-08-15`**). Dermed fortsatte `v1` å gjelde frem til loven trådte i kraft (i tråd med skjemaets eksklusive `gyldig-til`-konvensjon, altså `gyldig-til="2005-08-15"` når dette er bekreftet i gjennomgangen av `OBS/OUT-OF-SYNC`-kommentarene).

---

## 4. Referanser

- [Lovdata — Borettslagsloven 1960 § 9](https://lovdata.no/lov/1960-02-04-2/%C2%A79)
- [Rettsregel — Burettslagslova § 14-11](https://rettsregel.no/lover/burettslagslova/14-11/)
- [Regjeringen — Rundskriv H-17/05](https://www.regjeringen.no/no/dokumenter/rundskriv-h-1705/id109484/)
- [Huseierne — Vedtekter i borettslag](https://www.huseierne.no/alt-om-bolig/sameier-og-borettslag/borettslag/vedtekter/)
