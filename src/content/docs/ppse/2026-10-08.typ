#import "../_templates/starlight.typ" as starlight

#show: starlight.setup

#metadata((
  description: "Il progetto di laboratorio prevede una scheda con schematico e PCB in KiCad: simboli, footprint, net, bus, label e fogli gerarchici per organizzare il circuito.",
  lang: "it",
  title: "Progetto di laboratorio: schematico e PCB in KiCad",
))

= Progetto di laboratorio

Il progetto di laboratorio prevede la realizzazione di una scheda, con
schematico e PCB in KiCad, e il suo successivo assemblaggio fisico.

Il circuito si compone di cinque sezioni:

- alimentazione: step-down, step-up, mini-USB;
- MCU e memorie: RP2040, memoria flash, quarzo e altre connessioni;
- LED RGB: una serie di otto LED RGB, espandibile con una striscia LED esterna;
- interfaccia utente: pulsanti, LED di stato (`led-alive`) e buzzer;
- sensori: accelerometro, modulo Wi-Fi ESP-01, modulo GPS SAM-M8Q e sensore di
  temperatura.

KiCad è il software usato per realizzare prima lo schematico della scheda e poi
il posizionamento dei componenti sul PCB.

== Editor dello schematico

Lo schematico dovrebbe essere sempre considerato la *fonte di verità* del
progetto: elenca tutti i componenti con le loro connessioni, i valori e i
footprint.

Il simbolo è la rappresentazione funzionale del componente, mentre il footprint
è l'impronta fisica sulla scheda. Ogni simbolo ha dei pin di connessione,
ciascuno con le proprie proprietà elettriche. Il campo *valore* di ogni simbolo
indica il modello (part number) per i circuiti integrati, oppure il valore
elettrico nel caso di un resistore o di un condensatore.

=== Net

Collegando due componenti con un filo, KiCad crea automaticamente una *net*,
ovvero una connessione elettrica con un nome univoco.

Un pallino indica il punto di giunzione tra fili che si incrociano, mentre una
`x` indica un pin deliberatamente lasciato scollegato.

I simboli di potenza (es. `GND`, `+5V`) impongono proprietà elettriche alla net.
Se due punti dello schematico sono collegati a un simbolo di massa, appartengono
alla stessa net e sono elettricamente connessi anche se fisicamente separati.

Per gli schemi complessi si possono raggruppare i segnali in *bus*: più fili che
viaggiano in parallelo sono rappresentati da un'unica linea più spessa nello
schematico.

Le label servono ad assegnare un nome alle net e ne esistono di tre tipi:

- *local*: valgono solo nel foglio corrente;
- *global*: valgono in tutto il progetto e sono utili soprattutto per le reti di
  alimentazione;
- *hierarchical*: definiscono l'interfaccia del blocco e servono a portare i
  segnali dentro e fuori dal foglio gerarchico;

=== Fogli gerarchici

I fogli gerarchici permettono di suddividere lo schema in sottocircuiti,
rendendolo più pulito e facilitando il lavoro in team. Per il progetto creeremo
un foglio per ogni sezione del circuito elencata sopra.

Il foglio è collegato agli altri attraverso i pin (sheet pin) generati dal
posizionamento delle etichette gerarchiche.
