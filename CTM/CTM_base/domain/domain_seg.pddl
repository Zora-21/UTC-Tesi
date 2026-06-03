(define (domain urbantraffic)
  (:types junction link stage configuration)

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
  )

  (:functions 
    (turnrate ?x - stage ?r1 - link  ?r2 - link)   ;; tasso di svolta (veicoli/s)
    (capacity ?r - link)                            ;; capacità totale del link (veicoli)

    ;; --- capacità dei singoli segmenti (sempre C/3 per back-pressure uniforme) ---
    (cap_in   ?r - link)
    (cap_mid  ?r - link)
    (cap_out  ?r - link)

    ;; --- parametri stradali ---
    (length     ?r - link)  ;; lunghezza totale del link (metri)
    (free_speed ?r - link)  ;; velocità a flusso libero (m/s)

    ;; --- stato del link (tre serbatoi) ---
    (occ_in   ?r - link)    ;; veicoli nel primo tratto
    (occ_mid  ?r - link)    ;; veicoli nel secondo tratto
    (occ_out  ?r - link)    ;; veicoli nell'ultimo tratto (coda al semaforo)

    (counter   ?r - link)   ;; veicoli transitati (per il goal)

    ;; --- tempi di percorrenza locali (dinamici) ---
    (travel_time_in   ?r - link)   ;; tempo medio nel segmento in (o totale per 1 stadio)
    (travel_time_mid  ?r - link)   ;; tempo medio nel segmento mid (0 per 1 stadio)

    ;; --- memoria per rilevare variazioni dell'occupazione totale ---
    (prev_total ?r - link)   ;; occ_in + occ_mid + occ_out precedente

    ;; --- numero di segmenti (1.0, 2.0 o 3.0) ---
    (num_segments ?r - link)

    ;; --- semafori ---
    (confgreentime ?p - stage ?c - configuration)
    (greentime ?i - junction)
    (intertime ?i - junction)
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
  ;; SEZIONE 2: FLUSSO AL VERDE (sempre in occ_in)
  ;; =================================================================

  (:process flowrun_green
    :parameters (?p - stage ?r1 ?r2 - link)
    :precondition (and 
      (active ?p)
      (> (occ_out ?r1) 0.0)
      (> (turnrate ?p ?r1 ?r2) 0.0)
      (< (occ_in ?r2) (cap_in ?r2))
    )
    :effect (and
      (increase (occ_in  ?r2) (* #t (turnrate ?p ?r1 ?r2)))
      (decrease (occ_out ?r1) (* #t (turnrate ?p ?r1 ?r2)))
      (increase (counter  ?r2) (* #t (turnrate ?p ?r1 ?r2)))
    )
  )

  ;; =================================================================
  ;; SEZIONE 3: TRANSITO INTERNO (con back‑pressure e num_segments)
  ;; =================================================================

  ;; Solo per 1 segmento: in → out diretto
  (:process transit_in_to_out
    :parameters (?r - link)
    :precondition (and
      (> (occ_in ?r) 0.0)
      (> (travel_time_in ?r) 0.0)
      (< (occ_out ?r) (cap_out ?r))
      (= (num_segments ?r) 1.0)
    )
    :effect (and
      (decrease (occ_in  ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
      (increase (occ_out ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
    )
  )

  ;; Per >=2 segmenti: in → mid
  (:process transit_in_to_mid
    :parameters (?r - link)
    :precondition (and
      (> (occ_in ?r) 0.0)
      (> (travel_time_in ?r) 0.0)
      (< (occ_mid ?r) (cap_mid ?r))
      (>= (num_segments ?r) 2.0)
    )
    :effect (and
      (decrease (occ_in  ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
      (increase (occ_mid ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
    )
  )

  ;; Per >=2 segmenti: mid → out
  (:process transit_mid_to_out
    :parameters (?r - link)
    :precondition (and
      (> (occ_mid ?r) 0.0)
      (> (travel_time_mid ?r) 0.0)
      (< (occ_out ?r) (cap_out ?r))
      (>= (num_segments ?r) 2.0)
    )
    :effect (and
      (decrease (occ_mid ?r) (* #t (/ (occ_mid ?r) (travel_time_mid ?r))))
      (increase (occ_out ?r) (* #t (/ (occ_mid ?r) (travel_time_mid ?r))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 4: AGGIORNAMENTO UNIFICATO DEI TEMPI DI VIAGGIO
  ;; T = T_base * (1 + 0.15 * (n/(C-q))^4)   con n = occ_in+occ_mid, q = occ_out
  ;; =================================================================

  (:event recompute_travel_time_up
    :parameters (?r - link)
    :precondition (and
      (<= (capacity ?r) 10000.0)
      (>= (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)) (+ (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_out ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)))
      (assign (travel_time_in ?r)
              (/ (* (/ (* (length ?r) (- (capacity ?r) (occ_out ?r)))
                       (* (capacity ?r) (free_speed ?r)))
                    (+ 1.0
                       (* 0.15
                          (* (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))
                             (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))))))
                 (num_segments ?r)))
      (assign (travel_time_mid ?r)
              (/ (* (/ (* (length ?r) (- (capacity ?r) (occ_out ?r)))
                       (* (capacity ?r) (free_speed ?r)))
                    (+ 1.0
                       (* 0.15
                          (* (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))
                             (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))))))
                 (num_segments ?r)))
    )
  )

  (:event recompute_travel_time_down
    :parameters (?r - link)
    :precondition (and
      (<= (capacity ?r) 10000.0)
      (<= (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)) (- (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_out ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)))
      (assign (travel_time_in ?r)
              (/ (* (/ (* (length ?r) (- (capacity ?r) (occ_out ?r)))
                       (* (capacity ?r) (free_speed ?r)))
                    (+ 1.0
                       (* 0.15
                          (* (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))
                             (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))))))
                 (num_segments ?r)))
      (assign (travel_time_mid ?r)
              (/ (* (/ (* (length ?r) (- (capacity ?r) (occ_out ?r)))
                       (* (capacity ?r) (free_speed ?r)))
                    (+ 1.0
                       (* 0.15
                          (* (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))
                             (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                                (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))))))
                 (num_segments ?r)))
    )
  )

  ;; =================================================================
  ;; SEZIONE 5: AZIONE DI CAMBIO CONFIGURAZIONE (tollerante)
  ;; =================================================================

  (:action changeConfiguration
    :parameters (?p - stage ?i - junction ?c1 ?c2 - configuration)
    :precondition (and
      (inter ?p)
      (controllable ?i)
      (>= (countcycle ?i) (cyclelimit))
      (endcycle ?i ?p)
      (>= (intertime ?i) (- (interlimit ?p) 1.5))
      (<  (intertime ?i) (- (interlimit ?p) 0.5))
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
  ;; SEZIONE 6: TRANSIZIONI DI STATO SEMAFORICHE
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