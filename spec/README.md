# Fixture e contratto del journal

`../docs/SYNC_SPEC.md` definisce il protocollo normativo. Ogni `case-*.jsonl`
contiene eventi d'ingresso, uno per riga; il file `.expected.json` associato è lo
stato canonico risultante. Le fixture sono dati sintetici e non richiedono rete,
database condivisi o credenziali.

Copertura minima:

| Fixture | Caso |
|---|---|
| `case-01` | LWW su campi indipendenti |
| `case-02` | Pareggio HLC e tie-break stabile |
| `case-03` | Assignment manuale prevale su auto |
| `case-04` | Tombstone come valore persistente |
| `case-05` | Operazione duplicata idempotente |
| `case-06` | Ordine inverso converge allo stesso stato |
| `case-07` | Versione sconosciuta ignorata con warning |
| `case-08` | Riga JSON corrotta saltata senza fermare il file |
| `case-09` | Proposta `discover` emessa dal worker e accettata da un client |

Le fixture con riga corrotta includono intenzionalmente una riga non JSON. I test
devono riportare un warning e continuare a processare le righe valide. La forma
canonica è descritta nella sezione 7 di `../docs/SYNC_SPEC.md`.
