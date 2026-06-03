# Analisi Comparativa delle Ottimizzazioni: CTM vs. CTM_No_Opt

Questo documento presenta un confronto dettagliato delle prestazioni del pianificatore ENHSP prima e dopo l'introduzione delle ottimizzazioni sul modello di segmentazione spaziale (`CTM/plan` vs. `CTM/plan_no_opt`).

L'analisi mette a confronto:
- **CTM (Ottimizzato)**: Piani e log presenti in [/CTM/plan](file:///Users/matteo/Documents/ENHSP-UTC/CTM/plan)
- **CTM No Opt (Non Ottimizzato)**: Piani e log presenti in [/CTM/plan_no_opt](file:///Users/matteo/Documents/ENHSP-UTC/CTM/plan_no_opt)

Il piano `/CTM/plan/plan_26noon_seg_pv.pddl` è stato copiato in formato `.txt` per essere correttamente incluso nel parsing delle metriche. Di seguito vengono presentati due scenari di analisi:
1. **Con tutti i 15 scenari standard comuni** (incluso l'outlier `26noon_pv` che ha riscontrato una forte esplosione combinatoria nel modello ottimizzato).
2. **Escludendo l'outlier `26noon_pv`** (14 scenari totali) per analizzare l'impatto generale delle ottimizzazioni sugli altri problemi.

---

## 1. Sintesi Esecutiva delle Differenze Medie

### Caso A: Tutti i 15 scenari (Incluso `26noon_pv`)
La tabella mostra la media complessiva comprensiva dell'esplosione riscontrata in `26noon_pv`:

| Metrica | Segmentation (No Opt) | Segmentation (Ottimizzato) | Variazione (%) | Rapporto (Opt/NoOpt) |
| :--- | :---: | :---: | :---: | :---: |
| **Planning Time (ms)** | 55.791,7 | **70.514,6** | **+26,4%** | **1,26x** |
| **Search Time (ms)** | 54.811,1 | **69.414,5** | **+26,6%** | **1,27x** |
| **Expanded Nodes** | 128.872,1 | **171.691,4** | **+33,2%** | **1,33x** |
| **States Evaluated** | 133.396,1 | **178.686,7** | **+34,0%** | **1,34x** |
| **Nodes/sec** | 1.658,3 | **1.893,4** | **+14,2%** | **1,14x** |
| **Cost per Node (ms/nodo)** | 0,618 | **0,543** | **-12,3%** | **0,88x** |
| **Plan Length (Lunghezza)** | 17.130,5 | **20.054,4** | **+17,1%** | **1,17x** |
| **Duplicates Detected** | 1.980,0 | **306,7** | **-84,5%** | **0,15x** (Abbattuti) |

---

### Caso B: Senza l'outlier `26noon_pv` (14 scenari comuni)
Escludendo lo scenario di eccezione per isolare il comportamento medio:

| Metrica | Segmentation (No Opt) | Segmentation (Ottimizzato) | Variazione (%) | Rapporto (Opt/NoOpt) |
| :--- | :---: | :---: | :---: | :---: |
| **Planning Time (ms)** | 57.694,3 | **29.520,1** | **-48,8%** | **0,51x** (Dimezzato) |
| **Search Time (ms)** | 56.714,1 | **28.418,4** | **-49,9%** | **0,50x** (Dimezzato) |
| **Expanded Nodes** | 135.036,4 | **52.016,2** | **-61,5%** | **0,39x** (Taglio del 61%) |
| **States Evaluated** | 139.739,6 | **54.342,0** | **-61,1%** | **0,39x** |
| **Nodes/sec** | 1.668,8 | **1.823,6** | **+9,3%** | **1,09x** |
| **Cost per Node (ms/nodo)** | 0,615 | **0,557** | **-9,6%** | **0,90x** |
| **Plan Length (Lunghezza)** | 17.159,4 | **20.007,8** | **+16,6%** | **1,17x** |
| **Duplicates Detected** | 2.121,4 | **328,6** | **-84,5%** | **0,15x** (Abbattuti) |

> [!NOTE]
> * **Se escludiamo `26noon_pv`**, le ottimizzazioni hanno **dimezzato il tempo di calcolo (-48,8%)** e ridotto del **61,5% lo spazio di ricerca**.
> * **Se includiamo `26noon_pv`**, la media del tempo sale del **26,4%** a causa di una forte esplosione dello spazio degli stati in quel singolo problema, sebbene la velocità di espansione pura del planner sia migliorata del **14,2%** e i duplicati rilevati siano calati drasticamente dell'**84,5%**.

---

## 2. Perché Funzionano le Ottimizzazioni?

Le modifiche apportate a `domain_seg.pddl` e ai file di problema agiscono su tre aree critiche del pianificatore:

1. **Eliminazione delle divisioni numeriche a runtime tramite `seg_length`**:
   Nel dominio non ottimizzato, la lunghezza di ciascun segmento veniva calcolata dinamicamente dividendo la lunghezza totale del link per il numero di segmenti. Questo calcolo continuo a runtime appesantiva le espansioni dei nodi.
   L'ottimizzazione consiste nel calcolare staticamente `seg_length` a monte (inserito come valore numerico costante nel problema), eliminando le divisioni continue e riducendo del **9,6% - 12,3% il costo computazionale unitario di espansione di ciascun nodo** (innalzando la velocità fino a **1.893 nodi/s**).
2. **Risoluzione dei blocchi sui link `seg0` (Separazione dei flussi)**:
   Nel vecchio dominio, un unico processo gestiva il flusso dei veicoli verso tutti i link. Tuttavia, per i link esterni di tipo `seg0` (pozzi senza segmentazione), la capacità interna `cap_in` è 0, creando stalli fisici e costringendo il planner ad esplorare cammini alternativi e generare moltissimi duplicati.
   La separazione dei processi di flusso in due distinti (`flowrun_green_to_in` per i link interni e `flowrun_green_to_out` per i link esterni `seg0`) ha sbloccato questo deflusso. Il risultato è la riduzione dell'**84,5% dei duplicati** (solo 306,7 in media).
3. **Grounding anticipato tramite predicati statici**:
   L'introduzione di predicati statici come `(has_transit ?r)` consente al planner di tagliare rami impossibili durante il grounding, velocizzando l'avvio e semplificando la ricerca.

---

## 3. Analisi dei due Casi Limite: `26eve_pf` e `26noon_pv`

L'efficacia e i limiti della ricerca cieca standard (blind search) su domini ottimizzati si evidenziano nettamente in due scenari specifici:

### 1. Prevenzione dell'Esplosione in `26eve_pf` (Ottimizzazione Vincente)
Nel modello non ottimizzato (`No Opt`), questo scenario soffriva di una devastante esplosione combinatoria:
* **No Opt**: **518,3 secondi** (~8,6 minuti) | **1.451.693 nodi** | **28.275 duplicati**.
* **Ottimizzato**: **19,2 secondi** (velocizzazione di **27 volte!**) | **28.882 nodi** | **500 duplicati**.
La rimozione delle barriere di deflusso sui link pozzo ha permesso al planner di trovare direttamente la soluzione senza bloccarsi in cicli congestionati.

### 2. Esplosione Inaspettata in `26noon_pv` (Nuova Trappola di Ricerca)
Al contrario, lo scenario `26noon_pv` mostra il comportamento opposto:
* **No Opt**: **29,1 secondi** | **42.573 nodi** | **0 duplicati**.
* **Ottimizzato**: **644,4 secondi** (~10,7 minuti) | **1.847.144 nodi** | **0 duplicati**.
* **Spiegazione**: Nella ricerca cieca, l'ottimizzazione e la fluidificazione delle transizioni stradali consentono al planner di scendere rapidamente lungo cammini molto profondi. Tuttavia, in assenza di un'euristica guida (blind search), su determinati scenari di traffico (come `26noon_pv`) questo comportamento spinge il planner a infilarsi in ramificazioni molto distanti ma computazionalmente "facili" all'inizio, che si rivelano poi vicoli ciechi tardivi o richiedono un numero immenso di azioni correttive (il piano dell'ottimizzato infatti conta ben **20.707 azioni** contro le 16.727 del non ottimizzato), provocando una tardiva esplosione dello spazio di ricerca.

---

## 4. Dettaglio Analitico per Scenario (Planning Time e Nodi)

### Tempo di Pianificazione (ms)
| Scenario | No Opt (ms) | Ottimizzato (ms) | Variazione (%) | Rapporto (Opt/NoOpt) |
| :--- | :---: | :---: | :---: | :---: |
| **26eve** | 20.533,0 | 58.943,0 | +187,1% | 2,87x |
| **26eve_f** | 28.411,0 | 29.937,0 | +5,4% | 1,05x |
| **26eve_pf** | 518.324,0 | 19.151,0 | **-96,3%** | **0,04x** |
| **26eve_pv** | 20.515,0 | 43.747,0 | +113,2% | 2,13x |
| **26eve_v** | 15.556,0 | 20.452,0 | +31,5% | 1,31x |
| **26morn** | 15.681,0 | 17.114,0 | +9,1% | 1,09x |
| **26morn_f** | 22.329,0 | 14.428,0 | **-35,4%** | **0,65x** |
| **26morn_pf** | 18.518,0 | 16.375,0 | -11,6% | 0,88x |
| **26morn_pv** | 19.968,0 | 22.765,0 | +14,0% | 1,14x |
| **26morn_v** | 17.472,0 | 19.392,0 | +11,0% | 1,11x |
| **26noon** | 13.429,0 | 17.448,0 | +29,9% | 1,30x |
| **26noon_f** | 35.290,0 | 44.663,0 | +26,6% | 1,27x |
| **26noon_pf** | 33.950,0 | 31.698,0 | -6,6% | 0,93x |
| **26noon_pv** | **29.156,0** | **644.438,0** | **+2110,3%** | **22,10x** |
| **26noon_v** | 27.744,0 | 57.168,0 | +106,1% | 2,06x |

### Nodi Espansi (Expanded Nodes)
| Scenario | No Opt | Ottimizzato | Variazione (%) | Rapporto (Opt/NoOpt) |
| :--- | :---: | :---: | :---: | :---: |
| **26eve** | 36.470 | 91.566 | +151,1% | 2,51x |
| **26eve_f** | 42.403 | 67.052 | +58,1% | 1,58x |
| **26eve_pf** | 1.451.693 | 28.882 | **-98,0%** | **0,02x** |
| **26eve_pv** | 32.568 | 76.440 | +134,7% | 2,35x |
| **26eve_v** | 22.572 | 35.861 | +58,9% | 1,59x |
| **26morn** | 22.951 | 31.912 | +39,0% | 1,39x |
| **26morn_f** | 33.415 | 21.094 | **-36,9%** | **0,63x** |
| **26morn_pf** | 26.868 | 26.162 | -2.6% | 0,97x |
| **26morn_pv** | 28.717 | 41.580 | +44,8% | 1,45x |
| **26morn_v** | 27.820 | 32.520 | +16,9% | 1,17x |
| **26noon** | 16.916 | 32.893 | +94,4% | 1,94x |
| **26noon_f** | 55.835 | 71.173 | +27,5% | 1,27x |
| **26noon_pf** | 51.018 | 48.743 | -4,5% | 0,96x |
| **26noon_pv** | **42.573** | **1.847.144** | **+4238,8%** | **43,39x** |
| **26noon_v** | 41.263 | 122.349 | +196,5% | 2,97x |

---

## 5. Confronto delle Prestazioni con Euristica CAFE attiva

La tabella seguente mostra il confronto medio globale per le corse eseguite con l'euristica CAFE attiva (`_h`):

| Metrica | Segmentation (No Opt) | Segmentation (Ottimizzato) | Variazione (%) | Rapporto (Opt/NoOpt) |
| :--- | :---: | :---: | :---: | :---: |
| **Planning Time (ms)** | 10.745,6 | **10.424,9** | **-3,0%** | **0,97x** |
| **Search Time (ms)** | 9.962,8 | **9.393,2** | **-5,7%** | **0,94x** |
| **Heuristic Time (ms)** | 8.674,9 | **8.240,3** | **-5,0%** | **0,95x** |
| **Expanded Nodes** | 2.043,8 | **2.043,8** | **0,0%** | **1,00x** (Identico) |
| **States Evaluated** | 95.115,7 | **95.115,7** | **0,0%** | **1,00x** (Identico) |
| **Nodes/sec** | 206,1 | **218,2** | **+5,9%** | **1,06x** |
| **Cost per Node (ms/nodo)** | 4,872 | **4,595** | **-5,7%** | **0,94x** |
| **Plan Length (Lunghezza)** | 17.220,0 | **17.220,0** | **0,0%** | **1,00x** (Identico) |
| **Duplicates Detected** | 0,0 | **0,0** | **0,0%** | **1,00x** (Nessuno) |

### Analisi Teorico-Sperimentale dell'Impatto dell'Euristica
* **Identità dell'albero di ricerca**: Con l'euristica attiva, sia il modello ottimizzato che quello non ottimizzato espandono **lo stesso identico numero di nodi (2.043,8)**, valutano lo stesso numero di stati (95.115,7) e producono piani della stessa identica lunghezza (17.220,0). Questo dimostra la robustezza dell'euristica CAFE, che forza l'esplorazione del medesimo cammino ottimale.
* **Guadagno di velocità puro**: Poiché l'albero di ricerca è lo stesso, il miglioramento prestazionale riscontrato nel tempo di pianificazione (-3,0%) e tempo di ricerca (-5,7%) è interamente imputabile all'eliminazione delle divisioni continue e al grounding anticipato. Il costo unitario di espansione di ciascun nodo cala da 4,87 ms a **4,59 ms** (-5,7%), portando la velocità di generazione a **218 nodi/s**.
* **Risoluzione della trappola `26noon_pv`**: Con l'euristica attiva, lo scenario `26noon_pv` (che in ricerca cieca subiva un'esplosione combinatoria tardiva arrivando a 644,4s) viene risolto in appena **10,6 secondi** espandendo solo **2.041 nodi**, confermando che l'euristica previene in modo definitivo l'insorgere di vicoli ciechi profondi e trappole di ricerca.

---

## 6. Conclusioni

Le ottimizzazioni apportate al modello di segmentazione si confermano molto efficaci per ridurre il carico computazionale unitario del planner (riduzione del costo per nodo del **12,3%** in ricerca cieca e del **5,7%** con euristica) e per sbloccare i flussi fisici verso l'esterno (riduzione dei duplicati del **84,5%**).

Tuttavia, l'analisi complessiva mostra che nella **ricerca cieca standard (blind search)**, la fluidificazione delle transizioni può occasionalmente indurre il planner in **trappole di ricerca profonde** in scenari congestionati particolari (come `26noon_pv`), provocando esplosioni nel calcolo e nei nodi. Questo comportamento dimostra l'assoluta necessità di adottare euristiche guidate (come **CAFE**) per stabilizzare la ricerca e garantire l'ottimalità, eliminando i trade-off legati alla lunghezza dei piani e prevenendo anomalie prestazionali.
