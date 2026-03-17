;; title: latte-art-observability
;; version: 1.0.0
;; summary: Pattern-based system health monitoring and observability
;; description: Traces milk foam patterns as metaphors for service traces,
;;              providing real-time health scoring and anomaly detection.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-pattern (err u201))
(define-constant err-invalid-health-score (err u202))
(define-constant err-pattern-not-found (err u203))
(define-constant err-service-not-found (err u204))
(define-constant err-alert-not-found (err u205))
(define-constant err-invalid-threshold (err u206))
(define-constant max-health-score u100)
(define-constant min-health-score u0)
(define-constant critical-threshold u30)
(define-constant warning-threshold u60)
(define-constant healthy-threshold u80)

;; Pattern types for categorization
(define-constant pattern-heart "heart")
(define-constant pattern-rosetta "rosetta")
(define-constant pattern-tulip "tulip")
(define-constant pattern-swan "swan")
(define-constant pattern-leaf "leaf")

;; Data Variables
(define-data-var total-patterns-reported uint u0)
(define-data-var total-alerts-triggered uint u0)
(define-data-var global-health-score uint u100)
(define-data-var active-services uint u0)

;; Data Maps

;; Pattern trace records
(define-map pattern-traces
  uint
  {
    pattern-type: (string-ascii 20),
    service-name: (string-ascii 50),
    timestamp: uint,
    health-score: uint,
    reporter: principal,
    metadata: (string-ascii 100)
  }
)

;; Service health tracking
(define-map service-health
  (string-ascii 50)
  {
    current-score: uint,
    last-updated: uint,
    total-reports: uint,
    average-score: uint,
    is-monitored: bool,
    owner: principal
  }
)

;; Alert records
(define-map alerts
  uint
  {
    service-name: (string-ascii 50),
    alert-type: (string-ascii 20),
    severity: (string-ascii 10),
    health-score: uint,
    timestamp: uint,
    acknowledged: bool,
    acknowledged-by: (optional principal)
  }
)

;; Pattern analytics
(define-map pattern-analytics
  (string-ascii 20)
  {
    total-count: uint,
    average-health: uint,
    last-seen: uint,
    best-score: uint,
    worst-score: uint
  }
)

;; Anomaly detection history
(define-map anomaly-records
  uint
  {
    service-name: (string-ascii 50),
    detected-at: uint,
    pattern-deviation: uint,
    score-drop: uint,
    auto-resolved: bool
  }
)

;; Public Functions

;; Register a service for monitoring
(define-public (register-monitored-service (service-name (string-ascii 50)))
  (let
    (
      (existing (map-get? service-health service-name))
    )
    (asserts! (is-none existing) err-invalid-pattern)
    (map-set service-health
      service-name
      {
        current-score: u100,
        last-updated: stacks-block-height,
        total-reports: u0,
        average-score: u100,
        is-monitored: true,
        owner: tx-sender
      }
    )
    (var-set active-services (+ (var-get active-services) u1))
    (ok true)
  )
)

;; Report a pattern trace
(define-public (report-pattern (pattern-type (string-ascii 20)) (service-name (string-ascii 50)) (health-score uint) (metadata (string-ascii 100)))
  (let
    (
      (trace-id (var-get total-patterns-reported))
      (service (unwrap! (map-get? service-health service-name) err-service-not-found))
      (current-avg (get average-score service))
      (total-reports (get total-reports service))
      (new-avg (/ (+ (* current-avg total-reports) health-score) (+ total-reports u1)))
    )
    (asserts! (and (>= health-score min-health-score) (<= health-score max-health-score)) err-invalid-health-score)
    (asserts! (get is-monitored service) err-service-not-found)
    
    ;; Record the pattern trace
    (map-set pattern-traces
      trace-id
      {
        pattern-type: pattern-type,
        service-name: service-name,
        timestamp: stacks-block-height,
        health-score: health-score,
        reporter: tx-sender,
        metadata: metadata
      }
    )
    
    ;; Update service health
    (map-set service-health
      service-name
      (merge service {
        current-score: health-score,
        last-updated: stacks-block-height,
        total-reports: (+ total-reports u1),
        average-score: new-avg
      })
    )
    
    ;; Update pattern analytics
    (unwrap! (update-pattern-analytics pattern-type health-score) err-invalid-pattern)
    
    ;; Check for alerts
    (unwrap! (check-and-trigger-alert service-name health-score) err-invalid-health-score)
    
    (var-set total-patterns-reported (+ trace-id u1))
    (ok trace-id)
  )
)

;; Trigger alert if health score crosses threshold
(define-private (check-and-trigger-alert (service-name (string-ascii 50)) (health-score uint))
  (let
    (
      (alert-id (var-get total-alerts-triggered))
      (severity (if (<= health-score critical-threshold)
                    "critical"
                    (if (<= health-score warning-threshold)
                        "warning"
                        "info")))
    )
    (if (<= health-score warning-threshold)
      (begin
        (map-set alerts
          alert-id
          {
            service-name: service-name,
            alert-type: "health-degradation",
            severity: severity,
            health-score: health-score,
            timestamp: stacks-block-height,
            acknowledged: false,
            acknowledged-by: none
          }
        )
        (var-set total-alerts-triggered (+ alert-id u1))
        (ok true)
      )
      (ok false)
    )
  )
)

;; Update pattern analytics
(define-private (update-pattern-analytics (pattern-type (string-ascii 20)) (health-score uint))
  (let
    (
      (current-stats (default-to
        { total-count: u0, average-health: u100, last-seen: u0, best-score: u0, worst-score: u100 }
        (map-get? pattern-analytics pattern-type)
      ))
      (total (get total-count current-stats))
      (current-avg (get average-health current-stats))
      (new-avg (if (is-eq total u0)
                   health-score
                   (/ (+ (* current-avg total) health-score) (+ total u1))))
      (best (if (> health-score (get best-score current-stats)) health-score (get best-score current-stats)))
      (worst (if (< health-score (get worst-score current-stats)) health-score (get worst-score current-stats)))
    )
    (map-set pattern-analytics
      pattern-type
      {
        total-count: (+ total u1),
        average-health: new-avg,
        last-seen: stacks-block-height,
        best-score: best,
        worst-score: worst
      }
    )
    (ok true)
  )
)

;; Acknowledge an alert
(define-public (acknowledge-alert (alert-id uint))
  (let
    (
      (alert (unwrap! (map-get? alerts alert-id) err-alert-not-found))
    )
    (map-set alerts
      alert-id
      (merge alert {
        acknowledged: true,
        acknowledged-by: (some tx-sender)
      })
    )
    (ok true)
  )
)

;; Update global health score
(define-public (update-global-health)
  (let
    (
      (active (var-get active-services))
    )
    (if (> active u0)
      (begin
        ;; This would calculate based on all services
        ;; Simplified for demonstration
        (ok (var-get global-health-score))
      )
      (ok u100)
    )
  )
)

;; Deactivate service monitoring
(define-public (deactivate-monitoring (service-name (string-ascii 50)))
  (let
    (
      (service (unwrap! (map-get? service-health service-name) err-service-not-found))
    )
    (asserts! (is-eq tx-sender (get owner service)) err-owner-only)
    (map-set service-health
      service-name
      (merge service { is-monitored: false })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get pattern trace details
(define-read-only (get-pattern-trace (trace-id uint))
  (ok (map-get? pattern-traces trace-id))
)

;; Get service health
(define-read-only (get-service-health (service-name (string-ascii 50)))
  (ok (map-get? service-health service-name))
)

;; Get alert details
(define-read-only (get-alert (alert-id uint))
  (ok (map-get? alerts alert-id))
)

;; Get pattern analytics
(define-read-only (get-pattern-analytics (pattern-type (string-ascii 20)))
  (ok (map-get? pattern-analytics pattern-type))
)

;; Get global health score
(define-read-only (get-global-health-score)
  (ok (var-get global-health-score))
)

;; Get total patterns reported
(define-read-only (get-total-patterns-reported)
  (ok (var-get total-patterns-reported))
)

;; Get total alerts
(define-read-only (get-total-alerts)
  (ok (var-get total-alerts-triggered))
)

;; Get active services count
(define-read-only (get-active-services-count)
  (ok (var-get active-services))
)

;; Check if service health is critical
(define-read-only (is-service-critical (service-name (string-ascii 50)))
  (let
    (
      (service (unwrap! (map-get? service-health service-name) err-service-not-found))
    )
    (ok (<= (get current-score service) critical-threshold))
  )
)

;; Get health status description
(define-read-only (get-health-status (service-name (string-ascii 50)))
  (let
    (
      (service (unwrap! (map-get? service-health service-name) err-service-not-found))
      (score (get current-score service))
    )
    (ok (if (<= score critical-threshold)
            "critical"
            (if (<= score warning-threshold)
                "warning"
                (if (<= score healthy-threshold)
                    "healthy"
                    "excellent"))))
  )
)

