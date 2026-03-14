;; WildCore - Natural Resource Stewardship, Wildlife Corridor Planning,
;; and Species Protection Priorities on the Stacks Blockchain
;;
;; This contract enables decentralized governance of:
;;   - Natural resource zones and stewardship assignments
;;   - Wildlife corridor registration and status tracking
;;   - Species protection tiers and priority listings
;;   - Steward proposals, voting, and execution
;;   - Funding allocation for conservation efforts

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER              (err u100))
(define-constant ERR-NOT-STEWARD            (err u101))
(define-constant ERR-NOT-FOUND              (err u102))
(define-constant ERR-ALREADY-EXISTS         (err u103))
(define-constant ERR-INVALID-PARAMS         (err u104))
(define-constant ERR-UNAUTHORIZED           (err u105))
(define-constant ERR-PROPOSAL-CLOSED        (err u106))
(define-constant ERR-ALREADY-VOTED          (err u107))
(define-constant ERR-VOTING-OPEN            (err u108))
(define-constant ERR-INSUFFICIENT-FUNDS     (err u109))
(define-constant ERR-CORRIDOR-INACTIVE      (err u110))
(define-constant ERR-SPECIES-NOT-LISTED     (err u111))
(define-constant ERR-INVALID-TIER           (err u112))
(define-constant ERR-ZONE-LOCKED            (err u113))
(define-constant ERR-SELF-VOTE              (err u114))

;; Protection tiers (1 = critical, 2 = endangered, 3 = vulnerable, 4 = watch)
(define-constant TIER-CRITICAL    u1)
(define-constant TIER-ENDANGERED  u2)
(define-constant TIER-VULNERABLE  u3)
(define-constant TIER-WATCH       u4)

;; Proposal types
(define-constant PROPOSAL-ADD-CORRIDOR    u1)
(define-constant PROPOSAL-CLOSE-CORRIDOR  u2)
(define-constant PROPOSAL-LIST-SPECIES    u3)
(define-constant PROPOSAL-DELIST-SPECIES  u4)
(define-constant PROPOSAL-ASSIGN-STEWARD  u5)
(define-constant PROPOSAL-FUND-ZONE       u6)
(define-constant PROPOSAL-LOCK-ZONE       u7)

;; Voting parameters
(define-constant VOTING-PERIOD-BLOCKS     u1440)  ;; ~10 days at ~10 min/block
(define-constant QUORUM-THRESHOLD         u3)     ;; minimum votes to pass
(define-constant APPROVAL-NUMERATOR       u2)
(define-constant APPROVAL-DENOMINATOR     u3)     ;; 2/3 supermajority

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; --- Governance ---
(define-data-var proposal-nonce uint u0)
(define-data-var zone-nonce      uint u0)
(define-data-var corridor-nonce  uint u0)
(define-data-var treasury-balance uint u0)

;; Registered stewards (address => active)
(define-map stewards
  { steward: principal }
  {
    active:        bool,
    registered-at: uint,
    zones-managed: uint,
    reputation:    uint  ;; 0-100 score updated by contract
  }
)

;; --- Resource Zones ---
;; A zone is a bounded natural-resource area assigned to a steward
(define-map resource-zones
  { zone-id: uint }
  {
    name:          (string-ascii 64),
    description:   (string-ascii 256),
    region:        (string-ascii 64),
    steward:       principal,
    locked:        bool,           ;; locked zones cannot be reassigned
    funded-amount: uint,           ;; STX (in micro-STX) allocated
    created-at:    uint,
    updated-at:    uint,
    active:        bool
  }
)

;; Steward -> list of zone IDs (tracked via counter per steward)
(define-map steward-zone-count
  { steward: principal }
  { count: uint }
)

(define-map steward-zones
  { steward: principal, index: uint }
  { zone-id: uint }
)

;; --- Wildlife Corridors ---
;; A corridor connects two zones to allow species movement
(define-map wildlife-corridors
  { corridor-id: uint }
  {
    name:        (string-ascii 64),
    description: (string-ascii 256),
    zone-a:      uint,
    zone-b:      uint,
    length-km:   uint,
    status:      (string-ascii 16),  ;; "proposed" | "active" | "closed"
    proposed-by: principal,
    created-at:  uint,
    updated-at:  uint
  }
)

;; --- Species Registry ---
;; Species are identified by a unique slug (e.g. "canis-lupus")
(define-map species-registry
  { species-id: (string-ascii 64) }
  {
    common-name:         (string-ascii 64),
    scientific-name:     (string-ascii 128),
    protection-tier:     uint,           ;; 1-4
    primary-zone:        uint,
    corridor-dependency: bool,           ;; relies on corridors for survival
    listed-at:           uint,
    listed-by:           principal,
    active:              bool
  }
)

;; Track which zones a species inhabits
(define-map species-zone-presence
  { species-id: (string-ascii 64), zone-id: uint }
  { confirmed: bool, last-verified: uint }
)

;; Track which corridors a species uses
(define-map species-corridor-use
  { species-id: (string-ascii 64), corridor-id: uint }
  { confirmed: bool, last-verified: uint }
)

;; --- Governance Proposals ---
(define-map proposals
  { proposal-id: uint }
  {
    proposer:       principal,
    proposal-type:  uint,
    description:    (string-ascii 256),
    target-id:      uint,              ;; zone-id, corridor-id, or 0
    target-species: (string-ascii 64),
    aux-principal:  principal,         ;; used for assign-steward proposals
    aux-uint:       uint,              ;; tier, fund-amount, etc.
    votes-for:      uint,
    votes-against:  uint,
    status:         (string-ascii 16), ;; "open" | "passed" | "rejected" | "executed"
    created-at:     uint,
    closes-at:      uint
  }
)

;; Track individual votes to prevent double-voting
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, cast-at: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-active-steward (addr principal))
  (match (map-get? stewards { steward: addr })
    entry (get active entry)
    false
  )
)

(define-private (zone-exists (zone-id uint))
  (is-some (map-get? resource-zones { zone-id: zone-id }))
)

(define-private (corridor-exists (corridor-id uint))
  (is-some (map-get? wildlife-corridors { corridor-id: corridor-id }))
)

(define-private (species-exists (species-id (string-ascii 64)))
  (is-some (map-get? species-registry { species-id: species-id }))
)

(define-private (valid-tier (tier uint))
  (and (>= tier TIER-CRITICAL) (<= tier TIER-WATCH))
)

(define-private (proposal-is-open (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    p (and
        (is-eq (get status p) "open")
        (<= stacks-block-height (get closes-at p))
      )
    false
  )
)

;; Increment a steward's zone count and record the zone mapping
(define-private (record-steward-zone (steward principal) (zone-id uint))
  (let (
    (current (default-to { count: u0 }
               (map-get? steward-zone-count { steward: steward })))
    (idx (get count current))
  )
    (map-set steward-zone-count { steward: steward } { count: (+ idx u1) })
    (map-set steward-zones { steward: steward, index: idx } { zone-id: zone-id })
  )
)

;; Update reputation score (capped at 0-100)
(define-private (adjust-reputation (steward principal) (delta int))
  (match (map-get? stewards { steward: steward })
    entry
      (let (
        (current (get reputation entry))
        (new-val  (if (< delta 0)
                    (if (> (to-uint (- 0 delta)) current)
                      u0
                      (- current (to-uint (- 0 delta)))
                    )
                    (let ((added (+ current (to-uint delta))))
                      (if (> added u100) u100 added)
                    )
                  ))
      )
        (map-set stewards { steward: steward }
          (merge entry { reputation: new-val }))
      )
    false
  )
)

;; ============================================================
;; STEWARD MANAGEMENT
;; ============================================================

;; Register a new steward (owner only)
(define-public (register-steward (steward principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? stewards { steward: steward })) ERR-ALREADY-EXISTS)
    (map-set stewards { steward: steward }
      {
        active:        true,
        registered-at: stacks-block-height,
        zones-managed: u0,
        reputation:    u50
      }
    )
    (ok steward)
  )
)

;; Deactivate a steward (owner only)
(define-public (deactivate-steward (steward principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? stewards { steward: steward })
      entry
        (begin
          (map-set stewards { steward: steward }
            (merge entry { active: false }))
          (ok steward)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Reactivate a previously deactivated steward
(define-public (reactivate-steward (steward principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? stewards { steward: steward })
      entry
        (begin
          (map-set stewards { steward: steward }
            (merge entry { active: true }))
          (ok steward)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Read steward info
(define-read-only (get-steward (steward principal))
  (map-get? stewards { steward: steward })
)

;; ============================================================
;; RESOURCE ZONE MANAGEMENT
;; ============================================================

;; Create a new resource zone (stewards only)
(define-public (create-zone
    (name        (string-ascii 64))
    (description (string-ascii 256))
    (region      (string-ascii 64))
  )
  (begin
    (asserts! (is-active-steward tx-sender) ERR-NOT-STEWARD)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len region) u0) ERR-INVALID-PARAMS)
    (let (
      (zone-id (+ (var-get zone-nonce) u1))
    )
      (var-set zone-nonce zone-id)
      (map-set resource-zones { zone-id: zone-id }
        {
          name:          name,
          description:   description,
          region:        region,
          steward:       tx-sender,
          locked:        false,
          funded-amount: u0,
          created-at:    stacks-block-height,
          updated-at:    stacks-block-height,
          active:        true
        }
      )
      (record-steward-zone tx-sender zone-id)
      (match (map-get? stewards { steward: tx-sender })
        s (map-set stewards { steward: tx-sender }
            (merge s { zones-managed: (+ (get zones-managed s) u1) }))
        false
      )
      (ok zone-id)
    )
  )
)

;; Update zone description (assigned steward or owner)
(define-public (update-zone-description
    (zone-id     uint)
    (description (string-ascii 256))
  )
  (match (map-get? resource-zones { zone-id: zone-id })
    zone
      (begin
        (asserts! (or (is-owner) (is-eq tx-sender (get steward zone))) ERR-UNAUTHORIZED)
        (asserts! (not (get locked zone)) ERR-ZONE-LOCKED)
        (map-set resource-zones { zone-id: zone-id }
          (merge zone {
            description: description,
            updated-at:  stacks-block-height
          }))
        (ok zone-id)
      )
    ERR-NOT-FOUND
  )
)

;; Deactivate a zone (owner only)
(define-public (deactivate-zone (zone-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? resource-zones { zone-id: zone-id })
      zone
        (begin
          (map-set resource-zones { zone-id: zone-id }
            (merge zone { active: false, updated-at: stacks-block-height }))
          (ok zone-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Read zone info
(define-read-only (get-zone (zone-id uint))
  (map-get? resource-zones { zone-id: zone-id })
)

(define-read-only (get-zone-count)
  (var-get zone-nonce)
)

;; ============================================================
;; WILDLIFE CORRIDOR MANAGEMENT
;; ============================================================

;; Propose a new corridor (stewards only - also creates a governance proposal)
(define-public (propose-corridor
    (name        (string-ascii 64))
    (description (string-ascii 256))
    (zone-a      uint)
    (zone-b      uint)
    (length-km   uint)
  )
  (begin
    (asserts! (is-active-steward tx-sender) ERR-NOT-STEWARD)
    (asserts! (zone-exists zone-a) ERR-NOT-FOUND)
    (asserts! (zone-exists zone-b) ERR-NOT-FOUND)
    (asserts! (not (is-eq zone-a zone-b)) ERR-INVALID-PARAMS)
    (asserts! (> length-km u0) ERR-INVALID-PARAMS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (let (
      (corridor-id (+ (var-get corridor-nonce) u1))
    )
      (var-set corridor-nonce corridor-id)
      (map-set wildlife-corridors { corridor-id: corridor-id }
        {
          name:        name,
          description: description,
          zone-a:      zone-a,
          zone-b:      zone-b,
          length-km:   length-km,
          status:      "proposed",
          proposed-by: tx-sender,
          created-at:  stacks-block-height,
          updated-at:  stacks-block-height
        }
      )
      (let (
        (prop-id (+ (var-get proposal-nonce) u1))
      )
        (var-set proposal-nonce prop-id)
        (map-set proposals { proposal-id: prop-id }
          {
            proposer:       tx-sender,
            proposal-type:  PROPOSAL-ADD-CORRIDOR,
            description:    description,
            target-id:      corridor-id,
            target-species: "",
            aux-principal:  CONTRACT-OWNER,
            aux-uint:       u0,
            votes-for:      u0,
            votes-against:  u0,
            status:         "open",
            created-at:     stacks-block-height,
            closes-at:      (+ stacks-block-height VOTING-PERIOD-BLOCKS)
          }
        )
        (ok { corridor-id: corridor-id, proposal-id: prop-id })
      )
    )
  )
)

;; Activate a corridor (owner only, typically after governance approval)
(define-public (activate-corridor (corridor-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? wildlife-corridors { corridor-id: corridor-id })
      corridor
        (begin
          (map-set wildlife-corridors { corridor-id: corridor-id }
            (merge corridor {
              status:     "active",
              updated-at: stacks-block-height
            }))
          (ok corridor-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Close a corridor (owner only)
(define-public (close-corridor (corridor-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? wildlife-corridors { corridor-id: corridor-id })
      corridor
        (begin
          (map-set wildlife-corridors { corridor-id: corridor-id }
            (merge corridor {
              status:     "closed",
              updated-at: stacks-block-height
            }))
          (ok corridor-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Record that a species uses a specific corridor (stewards only)
(define-public (record-species-corridor-use
    (species-id  (string-ascii 64))
    (corridor-id uint)
  )
  (begin
    (asserts! (is-active-steward tx-sender) ERR-NOT-STEWARD)
    (asserts! (species-exists species-id) ERR-SPECIES-NOT-LISTED)
    (asserts! (corridor-exists corridor-id) ERR-NOT-FOUND)
    (match (map-get? wildlife-corridors { corridor-id: corridor-id })
      corridor
        (begin
          (asserts! (is-eq (get status corridor) "active") ERR-CORRIDOR-INACTIVE)
          (map-set species-corridor-use
            { species-id: species-id, corridor-id: corridor-id }
            { confirmed: true, last-verified: stacks-block-height })
          (adjust-reputation tx-sender 1)
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Read corridor info
(define-read-only (get-corridor (corridor-id uint))
  (map-get? wildlife-corridors { corridor-id: corridor-id })
)

(define-read-only (get-corridor-count)
  (var-get corridor-nonce)
)

(define-read-only (get-species-corridor-use
    (species-id  (string-ascii 64))
    (corridor-id uint)
  )
  (map-get? species-corridor-use { species-id: species-id, corridor-id: corridor-id })
)

;; ============================================================
;; SPECIES PROTECTION REGISTRY
;; ============================================================

;; List a new species (owner only)
(define-public (list-species
    (species-id      (string-ascii 64))
    (common-name     (string-ascii 64))
    (scientific-name (string-ascii 128))
    (protection-tier uint)
    (primary-zone    uint)
    (corridor-dep    bool)
  )
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (not (species-exists species-id)) ERR-ALREADY-EXISTS)
    (asserts! (valid-tier protection-tier) ERR-INVALID-TIER)
    (asserts! (zone-exists primary-zone) ERR-NOT-FOUND)
    (asserts! (> (len species-id) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len common-name) u0) ERR-INVALID-PARAMS)
    (map-set species-registry { species-id: species-id }
      {
        common-name:         common-name,
        scientific-name:     scientific-name,
        protection-tier:     protection-tier,
        primary-zone:        primary-zone,
        corridor-dependency: corridor-dep,
        listed-at:           stacks-block-height,
        listed-by:           tx-sender,
        active:              true
      }
    )
    (ok species-id)
  )
)

;; Update species protection tier (owner only)
(define-public (update-species-tier
    (species-id (string-ascii 64))
    (new-tier   uint)
  )
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (valid-tier new-tier) ERR-INVALID-TIER)
    (match (map-get? species-registry { species-id: species-id })
      species
        (begin
          (map-set species-registry { species-id: species-id }
            (merge species { protection-tier: new-tier }))
          (ok species-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Delist a species (owner only)
(define-public (delist-species (species-id (string-ascii 64)))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? species-registry { species-id: species-id })
      species
        (begin
          (map-set species-registry { species-id: species-id }
            (merge species { active: false }))
          (ok species-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Record species presence in a zone (stewards only)
(define-public (record-species-zone-presence
    (species-id (string-ascii 64))
    (zone-id    uint)
  )
  (begin
    (asserts! (is-active-steward tx-sender) ERR-NOT-STEWARD)
    (asserts! (species-exists species-id) ERR-SPECIES-NOT-LISTED)
    (asserts! (zone-exists zone-id) ERR-NOT-FOUND)
    (map-set species-zone-presence
      { species-id: species-id, zone-id: zone-id }
      { confirmed: true, last-verified: stacks-block-height })
    ;; Reward steward reputation for field verification
    (adjust-reputation tx-sender 2)
    (ok true)
  )
)

;; Read species info
(define-read-only (get-species (species-id (string-ascii 64)))
  (map-get? species-registry { species-id: species-id })
)

(define-read-only (get-species-zone-presence
    (species-id (string-ascii 64))
    (zone-id    uint)
  )
  (map-get? species-zone-presence { species-id: species-id, zone-id: zone-id })
)

;; ============================================================
;; GOVERNANCE - PROPOSALS AND VOTING
;; ============================================================

;; Create a governance proposal (stewards only)
(define-public (create-proposal
    (proposal-type  uint)
    (description    (string-ascii 256))
    (target-id      uint)
    (target-species (string-ascii 64))
    (aux-principal  principal)
    (aux-uint       uint)
  )
  (begin
    (asserts! (is-active-steward tx-sender) ERR-NOT-STEWARD)
    (asserts! (>= proposal-type u1) ERR-INVALID-PARAMS)
    (asserts! (<= proposal-type u7) ERR-INVALID-PARAMS)
    (asserts! (> (len description) u0) ERR-INVALID-PARAMS)
    (let (
      (proposal-id (+ (var-get proposal-nonce) u1))
    )
      (var-set proposal-nonce proposal-id)
      (map-set proposals { proposal-id: proposal-id }
        {
          proposer:       tx-sender,
          proposal-type:  proposal-type,
          description:    description,
          target-id:      target-id,
          target-species: target-species,
          aux-principal:  aux-principal,
          aux-uint:       aux-uint,
          votes-for:      u0,
          votes-against:  u0,
          status:         "open",
          created-at:     stacks-block-height,
          closes-at:      (+ stacks-block-height VOTING-PERIOD-BLOCKS)
        }
      )
      (ok proposal-id)
    )
  )
)

;; Cast a vote on an open proposal (stewards only, no self-voting)
(define-public (vote-on-proposal
    (proposal-id uint)
    (vote-for    bool)
  )
  (begin
    (asserts! (is-active-steward tx-sender) ERR-NOT-STEWARD)
    (asserts! (proposal-is-open proposal-id) ERR-PROPOSAL-CLOSED)
    (asserts! (is-none
                (map-get? proposal-votes
                  { proposal-id: proposal-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
        (begin
          (asserts! (not (is-eq tx-sender (get proposer proposal))) ERR-SELF-VOTE)
          (map-set proposal-votes
            { proposal-id: proposal-id, voter: tx-sender }
            { vote: vote-for, cast-at: stacks-block-height })
          (if vote-for
            (map-set proposals { proposal-id: proposal-id }
              (merge proposal { votes-for: (+ (get votes-for proposal) u1) }))
            (map-set proposals { proposal-id: proposal-id }
              (merge proposal { votes-against: (+ (get votes-against proposal) u1) }))
          )
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Close voting on a proposal after the voting period expires
(define-public (close-proposal (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (begin
        (asserts! (is-eq (get status proposal) "open") ERR-PROPOSAL-CLOSED)
        (asserts! (> stacks-block-height (get closes-at proposal)) ERR-VOTING-OPEN)
        (let (
          (for-votes     (get votes-for proposal))
          (against-votes (get votes-against proposal))
          (total-votes   (+ for-votes against-votes))
          (passed        (and
                           (>= total-votes QUORUM-THRESHOLD)
                           (>= (* for-votes APPROVAL-DENOMINATOR)
                               (* total-votes APPROVAL-NUMERATOR))))
        )
          (map-set proposals { proposal-id: proposal-id }
            (merge proposal {
              status: (if passed "passed" "rejected")
            }))
          (ok passed)
        )
      )
    ERR-NOT-FOUND
  )
)

;; Execute a passed proposal (owner only)
(define-public (execute-proposal (proposal-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? proposals { proposal-id: proposal-id })
      proposal
        (begin
          (asserts! (is-eq (get status proposal) "passed") ERR-PROPOSAL-CLOSED)
          (let (
            (ptype      (get proposal-type proposal))
            (tid        (get target-id proposal))
            (aux-addr   (get aux-principal proposal))
            (aux-amount (get aux-uint proposal))
          )
            ;; Dispatch on proposal type
            (if (is-eq ptype PROPOSAL-ADD-CORRIDOR)
              (try! (activate-corridor tid))
              u0
            )
            (if (is-eq ptype PROPOSAL-CLOSE-CORRIDOR)
              (try! (close-corridor tid))
              u0
            )
            (if (is-eq ptype PROPOSAL-LOCK-ZONE)
              (try! (lock-zone-internal tid))
              u0
            )
            (if (is-eq ptype PROPOSAL-ASSIGN-STEWARD)
              (try! (assign-steward-internal tid aux-addr))
              u0
            )
            (if (is-eq ptype PROPOSAL-FUND-ZONE)
              (try! (fund-zone-internal tid aux-amount))
              u0
            )
          )
          (map-set proposals { proposal-id: proposal-id }
            (merge proposal { status: "executed" }))
          (ok proposal-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Read proposal info
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-proposal-count)
  (var-get proposal-nonce)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

;; ============================================================
;; ZONE ADMINISTRATION INTERNALS (called via execute-proposal)
;; ============================================================

;; Lock a zone so its steward assignment cannot be changed
(define-private (lock-zone-internal (zone-id uint))
  (match (map-get? resource-zones { zone-id: zone-id })
    zone
      (begin
        (map-set resource-zones { zone-id: zone-id }
          (merge zone { locked: true, updated-at: stacks-block-height }))
        (ok zone-id)
      )
    ERR-NOT-FOUND
  )
)

;; Assign a new steward to a zone
(define-private (assign-steward-internal (zone-id uint) (new-steward principal))
  (match (map-get? resource-zones { zone-id: zone-id })
    zone
      (begin
        (asserts! (not (get locked zone)) ERR-ZONE-LOCKED)
        (asserts! (is-active-steward new-steward) ERR-NOT-STEWARD)
        (let ((old-steward (get steward zone)))
          (map-set resource-zones { zone-id: zone-id }
            (merge zone {
              steward:    new-steward,
              updated-at: stacks-block-height
            }))
          (adjust-reputation old-steward -5)
          (adjust-reputation new-steward 5)
          (match (map-get? stewards { steward: new-steward })
            s (map-set stewards { steward: new-steward }
                (merge s { zones-managed: (+ (get zones-managed s) u1) }))
            false
          )
          (record-steward-zone new-steward zone-id)
          (ok zone-id)
        )
      )
    ERR-NOT-FOUND
  )
)

;; Allocate treasury funds to a zone
(define-private (fund-zone-internal (zone-id uint) (amount uint))
  (match (map-get? resource-zones { zone-id: zone-id })
    zone
      (begin
        (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-FUNDS)
        (var-set treasury-balance (- (var-get treasury-balance) amount))
        (map-set resource-zones { zone-id: zone-id }
          (merge zone {
            funded-amount: (+ (get funded-amount zone) amount),
            updated-at:    stacks-block-height
          }))
        (ok zone-id)
      )
    ERR-NOT-FOUND
  )
)

;; ============================================================
;; TREASURY
;; ============================================================

;; Deposit STX into the WildCore treasury (anyone can contribute)
(define-public (deposit-to-treasury (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-PARAMS)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok (var-get treasury-balance))
  )
)

;; Emergency withdraw by owner
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-FUNDS)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok amount)
  )
)

;; Read treasury balance
(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

;; ============================================================
;; STEWARD ZONE QUERIES
;; ============================================================

(define-read-only (get-steward-zone-count (steward principal))
  (default-to { count: u0 } (map-get? steward-zone-count { steward: steward }))
)

(define-read-only (get-steward-zone-at (steward principal) (index uint))
  (map-get? steward-zones { steward: steward, index: index })
)

;; ============================================================
;; DASHBOARD / SUMMARY READS
;; ============================================================

;; Lightweight summary of overall contract state
(define-read-only (get-contract-summary)
  {
    owner:            CONTRACT-OWNER,
    total-zones:      (var-get zone-nonce),
    total-corridors:  (var-get corridor-nonce),
    total-proposals:  (var-get proposal-nonce),
    treasury-balance: (var-get treasury-balance),
    current-block:    stacks-block-height
  }
)

;; Preview the outcome of a proposal based on current tallies
(define-read-only (check-proposal-outcome (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (let (
        (for-votes   (get votes-for proposal))
        (total-votes (+ for-votes (get votes-against proposal)))
      )
        (some {
          status:           (get status proposal),
          votes-for:        for-votes,
          votes-against:    (get votes-against proposal),
          total-votes:      total-votes,
          quorum-met:       (>= total-votes QUORUM-THRESHOLD),
          supermajority-met: (if (> total-votes u0)
                               (>= (* for-votes APPROVAL-DENOMINATOR)
                                   (* total-votes APPROVAL-NUMERATOR))
                               false),
          voting-open:      (<= stacks-block-height (get closes-at proposal))
        })
      )
    none
  )
)
