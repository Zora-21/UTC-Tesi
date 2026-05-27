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
    (turnrate ?x - stage ?r1 - link  ?r2 - link)
    (capacity ?r - link)
    (length   ?r - link)
    (free_speed ?r - link)

    (occ_transit ?r - link)    ;; veicoli in viaggio nel tratto libero
    (occ_queue   ?r - link)    ;; veicoli fermi in coda al semaforo
    (counter     ?r - link)    ;; veicoli totali transitati

    (travel_time ?r - link)    ;; tempo di percorrenza attuale (secondi)
    (prev_total  ?r - link)    ;; valore precedente di occ_transit + occ_queue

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
  ;; SEZIONE 2: FLUSSO AL VERDE (coda a monte → transito a valle)
  ;; =================================================================

  (:process flowrun_green
    :parameters (?p - stage ?r1 ?r2 - link)
    :precondition (and 
      (active ?p)
      (> (occ_queue ?r1) 0.0)
      (> (turnrate ?p ?r1 ?r2) 0.0)

      ;; il link a valle ha spazio complessivo (transito + coda)
      (< (+ (occ_transit ?r2) (occ_queue ?r2)) (capacity ?r2))
    )
    :effect (and
      (increase (occ_transit ?r2) (* #t (turnrate ?p ?r1 ?r2)))
      (decrease (occ_queue   ?r1) (* #t (turnrate ?p ?r1 ?r2)))
      (increase (counter     ?r2) (* #t (turnrate ?p ?r1 ?r2)))
    )
  )

  ;; =================================================================
  ;; SEZIONE 3: TRANSITO INTERNO (transito → coda)
  ;; =================================================================

  (:process transit_to_queue
    :parameters (?r - link)
    :precondition (and
      (> (occ_transit ?r) 0.0)
      (> (travel_time ?r) 0.0)
      (< (occ_queue ?r) (capacity ?r))   ;; coda non satura
    )
    :effect (and
      (decrease (occ_transit ?r) (* #t (/ (occ_transit ?r) (travel_time ?r))))
      (increase (occ_queue   ?r) (* #t (/ (occ_transit ?r) (travel_time ?r))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 4: AGGIORNAMENTO DEL TEMPO DI VIAGGIO
  ;; =================================================================

  (:event recompute_travel_time_up
    :parameters (?r - link)
    :precondition (and
      (>= (+ (occ_transit ?r) (occ_queue ?r)) (+ (prev_total ?r) 0.2))    ;; aggiornamento se occ_transit + occ_queue aumenta di almeno 0.2 
      (> (- (capacity ?r) (occ_queue ?r)) 0.01)                           ;; spazio per il transito > 0
    )
    :effect (and
      (assign (prev_total ?r) (+ (occ_transit ?r) (occ_queue ?r)))
      
      ;; T_base = lunghezza * (C - q) / (C * v)
      ;; T = T_base * (1 + 0.15 * (n/(C-q))^4)
      (assign (travel_time ?r)
              (* (/ (* (length ?r) (- (capacity ?r) (occ_queue ?r)))
                    (* (capacity ?r) (free_speed ?r)))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r)))
                             (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r))))
                          (* (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r)))
                             (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r)))))))))
    )
  )

  (:event recompute_travel_time_down
    :parameters (?r - link)
    :precondition (and
      (<= (+ (occ_transit ?r) (occ_queue ?r)) (- (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_queue ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (occ_transit ?r) (occ_queue ?r)))
      (assign (travel_time ?r)
              (* (/ (* (length ?r) (- (capacity ?r) (occ_queue ?r)))
                    (* (capacity ?r) (free_speed ?r)))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r)))
                             (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r))))
                          (* (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r)))
                             (/ (occ_transit ?r) (- (capacity ?r) (occ_queue ?r)))))))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 5: AZIONE DI CAMBIO CONFIGURAZIONE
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