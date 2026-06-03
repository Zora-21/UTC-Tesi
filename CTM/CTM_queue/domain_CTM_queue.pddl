(define (domain urbantraffic)
  (:types junction link stage configuration)

  ;; =================================================================
  ;; PREDICATI
  ;; =================================================================
  (:predicates 
    (controllable ?i - junction)
    (inter ?p - stage)
    (active ?p - stage)
    (next ?p ?p1 - stage)
    (trigger ?i - junction)
    (contains ?i - junction ?p - stage)
    (endcycle ?i - junction ?p - stage)
    (activeconf ?i - junction ?c - configuration)
    (availableconf ?i - junction ?c - configuration)

    ;; Classificazione statica dei link
    (has_transit ?r - link)    ;; link con compartimento di transito (seg1 o seg2)
    (seg0 ?r - link)    ;; link non segmentato (solo coda di uscita)
    (seg1 ?r - link)    ;; link a 1 segmento intermedio + uscita sdoppiata
    (seg2 ?r - link)    ;; link a 2 segmenti intermedi + uscita sdoppiata
  )

  ;; =================================================================
  ;; FUNZIONI NUMERICHE
  ;; =================================================================
  (:functions 
    (turnrate   ?x - stage ?r1 - link ?r2 - link)
    (capacity   ?r - link)
    
    ;; Capacità dei compartimenti
    (cap_in     ?r - link)
    (cap_mid    ?r - link)          ;; usato solo per seg2
    (cap_out    ?r - link)          ;; capacità del tratto di uscita (transit + queue)
    
    (length     ?r - link)          ;; lunghezza totale (m)
    (seg_length ?r - link)          ;; lunghezza di un singolo segmento (m)
    (free_speed ?r - link)          ;; velocità a flusso libero (m/s)

    ;; Occupazione
    (occ_in     ?r - link)          ;; primo tratto (per seg1 e seg2)
    (occ_mid    ?r - link)          ;; secondo tratto (solo seg2)
    (occ_out_transit ?r - link)     ;; veicoli in movimento nell'ultimo tratto
    (occ_out_queue   ?r - link)     ;; veicoli fermi in coda al semaforo
    (counter    ?r - link)          ;; veicoli totali entrati nel link

    ;; Tempi di percorrenza locali
    (travel_time_in  ?r - link)
    (travel_time_mid ?r - link)     ;; solo per seg2
    (travel_time_out ?r - link)     ;; per l'ultimo tratto (transit)

    ;; Memoria per ricalcolo
    (prev_total ?r - link)          ;; per BPR globale (seg1) e multi
    (prev_occ_out_transit ?r - link) ;; per BPR locale dell'uscita

    ;; Semafori
    (confgreentime ?p - stage ?c - configuration)
    (greentime  ?i - junction)
    (intertime  ?i - junction)
    (interlimit ?p - stage)
    (countcycle ?i - junction)
    (cyclelimit)
  )

  ;; =================================================================
  ;; SEZIONE 1: GESTIONE SEMAFORICA
  ;; =================================================================

  (:event confgreenreached
    :parameters (?p - stage ?i - junction ?c - configuration)
    :precondition (and 
      (active ?p) (contains ?i ?p)
      (activeconf ?i ?c)
      (>= (greentime ?i) (confgreentime ?p ?c))
    )
    :effect (trigger ?i)
  )

  (:process keepgreen
    :parameters (?p - stage ?i - junction ?c - configuration)
    :precondition (and 
      (active ?p) (contains ?i ?p)
      (activeconf ?i ?c)
      (< (greentime ?i) (confgreentime ?p ?c))
    )
    :effect (increase (greentime ?i) (* #t 1))
  )

  ;; =================================================================
  ;; SEZIONE 2: FLUSSO AL VERDE (preleva dalla coda di uscita)
  ;; =================================================================

  ;; --- Verso link con zona di ingresso (seg1 o seg2) → usa has_transit ---
  (:process flowrun_green_to_in
    :parameters (?p - stage ?r1 ?r2 - link)
    :precondition (and 
      (active ?p)
      (has_transit ?r2)
      (> (occ_out_queue ?r1) 0.0)
      (> (turnrate ?p ?r1 ?r2) 0.0)
      (< (occ_in ?r2) (cap_in ?r2))
    )
    :effect (and
      (increase (occ_in  ?r2) (* #t (turnrate ?p ?r1 ?r2)))
      (decrease (occ_out_queue ?r1) (* #t (turnrate ?p ?r1 ?r2)))
      (increase (counter ?r2) (* #t (turnrate ?p ?r1 ?r2)))
    )
  )

  ;; --- Verso pozzo esterno (seg0) ---
  (:process flowrun_green_to_out
    :parameters (?p - stage ?r1 ?r2 - link)
    :precondition (and 
      (active ?p)
      (seg0 ?r2)
      (> (occ_out_queue ?r1) 0.0)
      (> (turnrate ?p ?r1 ?r2) 0.0)
      (< (occ_out_queue ?r2) (cap_out ?r2))
    )
    :effect (and
      (increase (occ_out_queue ?r2) (* #t (turnrate ?p ?r1 ?r2)))
      (decrease (occ_out_queue ?r1) (* #t (turnrate ?p ?r1 ?r2)))
      (increase (counter ?r2) (* #t (turnrate ?p ?r1 ?r2)))
    )
  )

  ;; =================================================================
  ;; SEZIONE 3: TRANSITO INTERNO
  ;; =================================================================

  ;; --- Link seg1: in → out_transit ---
  (:process transit_in_to_out_transit_seg1
    :parameters (?r - link)
    :precondition (and
      (seg1 ?r)
      (> (occ_in ?r) 0.0)
      (> (travel_time_in ?r) 0.0)
      (< (+ (occ_out_transit ?r) (occ_out_queue ?r)) (cap_out ?r))
    )
    :effect (and
      (decrease (occ_in ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
      (increase (occ_out_transit ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
    )
  )

  ;; --- Link seg2: in → mid ---
  (:process transit_in_to_mid
    :parameters (?r - link)
    :precondition (and
      (seg2 ?r)
      (> (occ_in ?r) 0.0)
      (> (travel_time_in ?r) 0.0)
      (< (occ_mid ?r) (cap_mid ?r))
    )
    :effect (and
      (decrease (occ_in ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
      (increase (occ_mid ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
    )
  )

  ;; --- Link seg2: mid → out_transit ---
  (:process transit_mid_to_out_transit
    :parameters (?r - link)
    :precondition (and
      (seg2 ?r)
      (> (occ_mid ?r) 0.0)
      (> (travel_time_mid ?r) 0.0)
      (< (+ (occ_out_transit ?r) (occ_out_queue ?r)) (cap_out ?r))
    )
    :effect (and
      (decrease (occ_mid ?r) (* #t (/ (occ_mid ?r) (travel_time_mid ?r))))
      (increase (occ_out_transit ?r) (* #t (/ (occ_mid ?r) (travel_time_mid ?r))))
    )
  )

  ;; --- Uscita per link segmentati (seg1 e seg2): out_transit → out_queue ---
  (:process transit_out_transit_to_queue
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (> (occ_out_transit ?r) 0.0)
      (> (travel_time_out ?r) 0.0)
    )
    :effect (and
      (decrease (occ_out_transit ?r) (* #t (/ (occ_out_transit ?r) (travel_time_out ?r))))
      (increase (occ_out_queue   ?r) (* #t (/ (occ_out_transit ?r) (travel_time_out ?r))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 4: AGGIORNAMENTO BPR DEI TEMPI DI VIAGGIO
  ;; =================================================================

  ;; ---- Uscita: BPR locale per seg0 (coda pura) ----
  (:event recompute_travel_time_out_seg0_up
    :parameters (?r - link)
    :precondition (and
      (seg0 ?r)
      (>= (occ_out_queue ?r) (+ (prev_total ?r) 0.2))
      (> (cap_out ?r) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (occ_out_queue ?r))
      (assign (travel_time_out ?r)
              (* (/ (length ?r) (free_speed ?r))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_out_queue ?r) (cap_out ?r))
                             (/ (occ_out_queue ?r) (cap_out ?r)))
                          (* (/ (occ_out_queue ?r) (cap_out ?r))
                             (/ (occ_out_queue ?r) (cap_out ?r))))))))
    )
  )

  (:event recompute_travel_time_out_seg0_down
    :parameters (?r - link)
    :precondition (and
      (seg0 ?r)
      (<= (occ_out_queue ?r) (- (prev_total ?r) 0.2))
      (> (cap_out ?r) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (occ_out_queue ?r))
      (assign (travel_time_out ?r)
              (* (/ (length ?r) (free_speed ?r))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_out_queue ?r) (cap_out ?r))
                             (/ (occ_out_queue ?r) (cap_out ?r)))
                          (* (/ (occ_out_queue ?r) (cap_out ?r))
                             (/ (occ_out_queue ?r) (cap_out ?r))))))))
    )
  )

  ;; ---- Per seg1: BPR globale (corretto dividendo per 2) ----
  (:event recompute_travel_time_1_up
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (seg1 ?r)
      (>= (+ (+ (occ_in ?r) (occ_out_transit ?r)) (occ_out_queue ?r))
          (+ (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_out_queue ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_out_transit ?r)) (occ_out_queue ?r)))
      (assign (travel_time_in ?r)
              (* (/ (* (length ?r) (- (capacity ?r) (occ_out_queue ?r)))
                    (* (* 2 (capacity ?r)) (free_speed ?r)))   ;; diviso 2 per il solo tratto in
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                (- (capacity ?r) (occ_out_queue ?r)))
                              (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                 (- (capacity ?r) (occ_out_queue ?r))))
                          (* (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                (- (capacity ?r) (occ_out_queue ?r)))
                             (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                (- (capacity ?r) (occ_out_queue ?r)))))))))
    )
  )

  (:event recompute_travel_time_1_down
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (seg1 ?r)
      (<= (+ (+ (occ_in ?r) (occ_out_transit ?r)) (occ_out_queue ?r))
          (- (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_out_queue ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_out_transit ?r)) (occ_out_queue ?r)))
      (assign (travel_time_in ?r)
              (* (/ (* (length ?r) (- (capacity ?r) (occ_out_queue ?r)))
                    (* (* 2 (capacity ?r)) (free_speed ?r)))   ;; diviso 2
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                (- (capacity ?r) (occ_out_queue ?r)))
                              (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                 (- (capacity ?r) (occ_out_queue ?r))))
                          (* (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                (- (capacity ?r) (occ_out_queue ?r)))
                             (/ (+ (occ_in ?r) (occ_out_transit ?r))
                                (- (capacity ?r) (occ_out_queue ?r)))))))))
    )
  )

  ;; ---- Per seg2: BPR locale su in e mid ----
  (:event recompute_travel_time_multi_up
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (seg2 ?r)
      (>= (+ (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out_transit ?r)) (occ_out_queue ?r))
          (+ (prev_total ?r) 0.2))
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out_transit ?r)) (occ_out_queue ?r)))
      (assign (travel_time_in ?r)
              (* (/ (seg_length ?r) (free_speed ?r))
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r)))
                          (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r))))))))
      (assign (travel_time_mid ?r)
              (* (/ (seg_length ?r) (free_speed ?r))
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r)))
                          (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r))))))))
    )
  )

  (:event recompute_travel_time_multi_down
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (seg2 ?r)
      (<= (+ (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out_transit ?r)) (occ_out_queue ?r))
          (- (prev_total ?r) 0.2))
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out_transit ?r)) (occ_out_queue ?r)))
      (assign (travel_time_in ?r)
              (* (/ (seg_length ?r) (free_speed ?r))
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r)))
                          (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r))))))))
      (assign (travel_time_mid ?r)
              (* (/ (seg_length ?r) (free_speed ?r))
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r)))
                          (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r))))))))
    )
  )

  ;; ---- Uscita: BPR locale per occ_out_transit (seg1 e seg2: usando seg_length) ----
  (:event recompute_travel_time_out_up
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (>= (occ_out_transit ?r) (+ (prev_occ_out_transit ?r) 0.2))
      (> (cap_out ?r) 0.01)
    )
    :effect (and
      (assign (prev_occ_out_transit ?r) (occ_out_transit ?r))
      (assign (travel_time_out ?r)
              (* (/ (seg_length ?r) (free_speed ?r))
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_out_transit ?r) (cap_out ?r))
                             (/ (occ_out_transit ?r) (cap_out ?r)))
                          (* (/ (occ_out_transit ?r) (cap_out ?r))
                             (/ (occ_out_transit ?r) (cap_out ?r))))))))
    )
  )

  (:event recompute_travel_time_out_down
    :parameters (?r - link)
    :precondition (and
      (has_transit ?r)
      (<= (occ_out_transit ?r) (- (prev_occ_out_transit ?r) 0.2))
      (> (cap_out ?r) 0.01)
    )
    :effect (and
      (assign (prev_occ_out_transit ?r) (occ_out_transit ?r))
      (assign (travel_time_out ?r)
              (* (/ (seg_length ?r) (free_speed ?r))
                  (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_out_transit ?r) (cap_out ?r))
                             (/ (occ_out_transit ?r) (cap_out ?r)))
                          (* (/ (occ_out_transit ?r) (cap_out ?r))
                             (/ (occ_out_transit ?r) (cap_out ?r))))))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 5: CAMBIO CONFIGURAZIONE SEMAFORICA (finestra completa)
  ;; =================================================================

  (:action changeConfiguration
    :parameters (?p - stage ?i - junction ?c1 ?c2 - configuration)
    :precondition (and
      (inter ?p)
      (controllable ?i)
      (>= (countcycle ?i) (cyclelimit))
      (endcycle ?i ?p)
      (= (intertime ?i) (- (interlimit ?p) 1))
      (availableconf ?i ?c2)
      (activeconf ?i ?c1)
      (not (activeconf ?i ?c2))
    )
    :effect (and 
      (not (activeconf ?i ?c1))
      (activeconf ?i ?c2)
      (assign (countcycle ?i) 0)
    )
  )

  ;; =================================================================
  ;; SEZIONE 6: TRANSIZIONI SEMAFORICHE
  ;; =================================================================

  (:event trigger-inter
    :parameters (?p - stage ?i - junction)
    :precondition (and
      (trigger ?i)
      (active ?p) (contains ?i ?p)
    )
    :effect (and
      (not (trigger ?i))
      (not (active ?p))
      (inter ?p)
      (assign (greentime ?i) 0)
    )
  )

  (:process keepinter
    :parameters (?p - stage ?i - junction)
    :precondition (and 
      (inter ?p) (contains ?i ?p)
      (< (intertime ?i) (interlimit ?p))
    )
    :effect (increase (intertime ?i) (* #t 1))
  )

  (:event trigger-change
    :parameters (?p ?p1 - stage ?i - junction)
    :precondition (and 
      (inter ?p) (contains ?i ?p)
      (next ?p ?p1)
      (>= (intertime ?i) (- (interlimit ?p) 0.1))
    )
    :effect (and
      (not (inter ?p))
      (active ?p1)
      (assign (intertime ?i) 0)
      (when (endcycle ?i ?p1) (increase (countcycle ?i) 1))
    )
  )
)