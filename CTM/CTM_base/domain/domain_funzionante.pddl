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

    ;; --- predicati statici di classificazione del link ---
    ;; Sostituiscono le comparazioni numeriche costanti nelle precondizioni
    ;; (capacity <= 10000, num_segments = 1, num_segments >= 2).
    ;; ENHSP li valuta a compile time durante il grounding:
    ;; riduce il numero di istanze attive e il costo di valutazione a runtime.
    (is_internal ?r - link)    ;; capacity <= 10000 (link interni, non sorgenti/uscite)
    (seg1        ?r - link)    ;; num_segments = 1
    (segmulti    ?r - link)    ;; num_segments >= 2
  )

  (:functions 
    (turnrate   ?x - stage ?r1 - link ?r2 - link)
    (capacity   ?r - link)
    (cap_in     ?r - link)
    (cap_mid    ?r - link)
    (cap_out    ?r - link)
    (length     ?r - link)
    (free_speed ?r - link)
    (occ_in     ?r - link)
    (occ_mid    ?r - link)
    (occ_out    ?r - link)
    (counter    ?r - link)
    (travel_time_in  ?r - link)
    (travel_time_mid ?r - link)
    (prev_total ?r - link)
    (num_segments ?r - link)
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
  ;; SEZIONE 2: FLUSSO AL VERDE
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
      (increase (counter ?r2) (* #t (turnrate ?p ?r1 ?r2)))
    )
  )

  ;; =================================================================
  ;; SEZIONE 3: TRANSITO INTERNO
  ;; =================================================================

  ;; num_segments = 1: in → out diretto
  (:process transit_in_to_out
    :parameters (?r - link)
    :precondition (and
      (seg1 ?r)
      (> (occ_in ?r) 0.0)
      (> (travel_time_in ?r) 0.0)
      (< (occ_out ?r) (cap_out ?r))
    )
    :effect (and
      (decrease (occ_in  ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
      (increase (occ_out ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
    )
  )

  ;; num_segments >= 2: in → mid
  (:process transit_in_to_mid
    :parameters (?r - link)
    :precondition (and
      (segmulti ?r)
      (> (occ_in ?r) 0.0)
      (> (travel_time_in ?r) 0.0)
      (< (occ_mid ?r) (cap_mid ?r))
    )
    :effect (and
      (decrease (occ_in  ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
      (increase (occ_mid ?r) (* #t (/ (occ_in ?r) (travel_time_in ?r))))
    )
  )

  ;; num_segments >= 2: mid → out
  (:process transit_mid_to_out
    :parameters (?r - link)
    :precondition (and
      (segmulti ?r)
      (> (occ_mid ?r) 0.0)
      (> (travel_time_mid ?r) 0.0)
      (< (occ_out ?r) (cap_out ?r))
    )
    :effect (and
      (decrease (occ_mid ?r) (* #t (/ (occ_mid ?r) (travel_time_mid ?r))))
      (increase (occ_out ?r) (* #t (/ (occ_mid ?r) (travel_time_mid ?r))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 4: AGGIORNAMENTO DEI TEMPI DI VIAGGIO (BPR adattato)
  ;;
  ;; num_segments = 1:
  ;;   T_in = T_base*(1+0.15*(n/(C-q))^4)  con n=occ_in+occ_mid, q=occ_out
  ;;   T_mid = 0
  ;;
  ;; num_segments >= 2:
  ;;   T_in  = T_seg*(1+0.15*(occ_in /cap_in )^4)
  ;;   T_mid = T_seg*(1+0.15*(occ_mid/cap_mid)^4)
  ;;   con T_seg = (length/num_segments)/free_speed
  ;; =================================================================

  ;; ---- num_segments = 1, occupazione in crescita ----
  (:event recompute_travel_time_1_up
    :parameters (?r - link)
    :precondition (and
      (is_internal ?r)
      (seg1 ?r)
      (>= (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)) (+ (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_out ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)))
      (assign (travel_time_in ?r)
              (* (/ (* (length ?r) (- (capacity ?r) (occ_out ?r)))
                    (* (capacity ?r) (free_speed ?r)))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                             (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))
                          (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                             (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))))))))
      (assign (travel_time_mid ?r) 0.0)
    )
  )

  ;; ---- num_segments = 1, occupazione in calo ----
  (:event recompute_travel_time_1_down
    :parameters (?r - link)
    :precondition (and
      (is_internal ?r)
      (seg1 ?r)
      (<= (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)) (- (prev_total ?r) 0.2))
      (> (- (capacity ?r) (occ_out ?r)) 0.01)
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)))
      (assign (travel_time_in ?r)
              (* (/ (* (length ?r) (- (capacity ?r) (occ_out ?r)))
                    (* (capacity ?r) (free_speed ?r)))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                             (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r))))
                          (* (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))
                             (/ (+ (occ_in ?r) (occ_mid ?r)) (- (capacity ?r) (occ_out ?r)))))))))
      (assign (travel_time_mid ?r) 0.0)
    )
  )

  ;; ---- num_segments >= 2, occupazione in crescita ----
  (:event recompute_travel_time_multi_up
    :parameters (?r - link)
    :precondition (and
      (is_internal ?r)
      (segmulti ?r)
      (>= (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)) (+ (prev_total ?r) 0.2))
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)))
      (assign (travel_time_in ?r)
              (* (/ (/ (length ?r) (num_segments ?r)) (free_speed ?r))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r)))
                          (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r))))))))
      (assign (travel_time_mid ?r)
              (* (/ (/ (length ?r) (num_segments ?r)) (free_speed ?r))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r)))
                          (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r))))))))
    )
  )

  ;; ---- num_segments >= 2, occupazione in calo ----
  (:event recompute_travel_time_multi_down
    :parameters (?r - link)
    :precondition (and
      (is_internal ?r)
      (segmulti ?r)
      (<= (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)) (- (prev_total ?r) 0.2))
    )
    :effect (and
      (assign (prev_total ?r) (+ (+ (occ_in ?r) (occ_mid ?r)) (occ_out ?r)))
      (assign (travel_time_in ?r)
              (* (/ (/ (length ?r) (num_segments ?r)) (free_speed ?r))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r)))
                          (* (/ (occ_in ?r) (cap_in ?r))
                             (/ (occ_in ?r) (cap_in ?r))))))))
      (assign (travel_time_mid ?r)
              (* (/ (/ (length ?r) (num_segments ?r)) (free_speed ?r))
                 (+ 1.0
                    (* 0.15
                       (* (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r)))
                          (* (/ (occ_mid ?r) (cap_mid ?r))
                             (/ (occ_mid ?r) (cap_mid ?r))))))))
    )
  )

  ;; =================================================================
  ;; SEZIONE 5: CAMBIO CONFIGURAZIONE SEMAFORICA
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
