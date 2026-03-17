;; title: espresso-scale-manager
;; version: 1.0.0
;; summary: Scales microservices horizontally based on espresso shot consumption
;; description: Manages service scaling by tracking coffee intake and triggering 
;;              automatic horizontal scaling when caffeine thresholds are met.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-shots (err u103))
(define-constant err-invalid-threshold (err u104))
(define-constant err-invalid-max-instances (err u105))
(define-constant err-service-not-registered (err u106))
(define-constant err-scaling-limit-reached (err u107))
(define-constant max-shots-per-record u10)
(define-constant min-threshold u1)
(define-constant max-instances-limit u100)

;; Data Variables
(define-data-var total-coffee-consumed uint u0)
(define-data-var total-scaling-events uint u0)
(define-data-var service-count uint u0)

;; Data Maps
;; Track coffee consumption per user
(define-map user-coffee-intake
  principal
  {
    total-shots: uint,
    last-recorded: uint,
    daily-count: uint
  }
)

;; Service registry with scaling configuration
(define-map services
  (string-ascii 50)
  {
    owner: principal,
    current-instances: uint,
    max-instances: uint,
    scaling-threshold: uint,
    total-scale-events: uint,
    is-active: bool
  }
)

;; Scaling history for analytics
(define-map scaling-events
  uint
  {
    service-name: (string-ascii 50),
    timestamp: uint,
    previous-instances: uint,
    new-instances: uint,
    triggered-by: principal,
    coffee-count: uint
  }
)

;; Team coffee tracking
(define-map team-coffee-stats
  (string-ascii 50)
  {
    total-team-shots: uint,
    member-count: uint,
    average-per-member: uint
  }
)

;; Public Functions

;; Record coffee consumption
(define-public (record-coffee (shots uint))
  (let
    (
      (caller tx-sender)
      (current-data (default-to 
        { total-shots: u0, last-recorded: u0, daily-count: u0 }
        (map-get? user-coffee-intake caller)
      ))
    )
    (asserts! (and (> shots u0) (<= shots max-shots-per-record)) err-invalid-shots)
    (map-set user-coffee-intake
      caller
      {
        total-shots: (+ (get total-shots current-data) shots),
        last-recorded: stacks-block-height,
        daily-count: (+ (get daily-count current-data) shots)
      }
    )
    (var-set total-coffee-consumed (+ (var-get total-coffee-consumed) shots))
    (ok shots)
  )
)

;; Register a new service for auto-scaling
(define-public (register-service (name (string-ascii 50)) (threshold uint) (max-inst uint))
  (let
    (
      (existing-service (map-get? services name))
    )
    (asserts! (is-none existing-service) err-already-exists)
    (asserts! (>= threshold min-threshold) err-invalid-threshold)
    (asserts! (and (> max-inst u0) (<= max-inst max-instances-limit)) err-invalid-max-instances)
    (map-set services
      name
      {
        owner: tx-sender,
        current-instances: u1,
        max-instances: max-inst,
        scaling-threshold: threshold,
        total-scale-events: u0,
        is-active: true
      }
    )
    (var-set service-count (+ (var-get service-count) u1))
    (ok true)
  )
)

;; Trigger scaling based on coffee consumption
(define-public (trigger-scaling (service-name (string-ascii 50)) (coffee-shots uint))
  (let
    (
      (service (unwrap! (map-get? services service-name) err-service-not-registered))
      (current-inst (get current-instances service))
      (max-inst (get max-instances service))
      (threshold (get scaling-threshold service))
      (new-instances (+ current-inst (/ coffee-shots threshold)))
      (actual-new-instances (if (> new-instances max-inst) max-inst new-instances))
      (event-id (var-get total-scaling-events))
    )
    (asserts! (get is-active service) err-service-not-registered)
    (asserts! (< current-inst max-inst) err-scaling-limit-reached)
    (asserts! (>= coffee-shots threshold) err-invalid-shots)
    
    ;; Record scaling event
    (map-set scaling-events
      event-id
      {
        service-name: service-name,
        timestamp: stacks-block-height,
        previous-instances: current-inst,
        new-instances: actual-new-instances,
        triggered-by: tx-sender,
        coffee-count: coffee-shots
      }
    )
    
    ;; Update service instances
    (map-set services
      service-name
      (merge service {
        current-instances: actual-new-instances,
        total-scale-events: (+ (get total-scale-events service) u1)
      })
    )
    
    (var-set total-scaling-events (+ event-id u1))
    (ok actual-new-instances)
  )
)

;; Scale down service instances
(define-public (scale-down (service-name (string-ascii 50)) (target-instances uint))
  (let
    (
      (service (unwrap! (map-get? services service-name) err-service-not-registered))
      (current-inst (get current-instances service))
    )
    (asserts! (is-eq tx-sender (get owner service)) err-owner-only)
    (asserts! (> target-instances u0) err-invalid-threshold)
    (asserts! (< target-instances current-inst) err-invalid-threshold)
    
    (map-set services
      service-name
      (merge service { current-instances: target-instances })
    )
    (ok target-instances)
  )
)

;; Update service configuration
(define-public (update-service-config (service-name (string-ascii 50)) (new-threshold uint) (new-max-inst uint))
  (let
    (
      (service (unwrap! (map-get? services service-name) err-service-not-registered))
    )
    (asserts! (is-eq tx-sender (get owner service)) err-owner-only)
    (asserts! (>= new-threshold min-threshold) err-invalid-threshold)
    (asserts! (<= new-max-inst max-instances-limit) err-invalid-max-instances)
    
    (map-set services
      service-name
      (merge service {
        scaling-threshold: new-threshold,
        max-instances: new-max-inst
      })
    )
    (ok true)
  )
)

;; Deactivate a service
(define-public (deactivate-service (service-name (string-ascii 50)))
  (let
    (
      (service (unwrap! (map-get? services service-name) err-service-not-registered))
    )
    (asserts! (is-eq tx-sender (get owner service)) err-owner-only)
    (map-set services
      service-name
      (merge service { is-active: false })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get user coffee statistics
(define-read-only (get-user-coffee-stats (user principal))
  (ok (map-get? user-coffee-intake user))
)

;; Get service information
(define-read-only (get-service-info (service-name (string-ascii 50)))
  (ok (map-get? services service-name))
)

;; Get scaling event details
(define-read-only (get-scaling-event (event-id uint))
  (ok (map-get? scaling-events event-id))
)

;; Get total coffee consumed globally
(define-read-only (get-total-coffee-consumed)
  (ok (var-get total-coffee-consumed))
)

;; Get total scaling events
(define-read-only (get-total-scaling-events)
  (ok (var-get total-scaling-events))
)

;; Get total registered services
(define-read-only (get-service-count)
  (ok (var-get service-count))
)

;; Calculate recommended instances based on coffee intake
(define-read-only (calculate-recommended-instances (service-name (string-ascii 50)) (coffee-shots uint))
  (let
    (
      (service (unwrap! (map-get? services service-name) err-service-not-registered))
      (threshold (get scaling-threshold service))
      (max-inst (get max-instances service))
      (recommended (+ u1 (/ coffee-shots threshold)))
    )
    (ok (if (> recommended max-inst) max-inst recommended))
  )
)

