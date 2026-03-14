;; title: SetListDAO
;; version: 1.0.0
;; summary: A DAO for curating shared music experiences
;; description: SetListDAO allows listeners to collaboratively govern track rotation,
;;              discovery feeds, and genre weighting through decentralized on-chain proposals and voting.

;; ============================================================
;; Traits
;; ============================================================
;; (none required for this standalone contract)

;; ============================================================
;; Constants
;; ============================================================

;; Contract deployer / administrator
(define-constant CONTRACT-OWNER tx-sender)

;; ---- Error codes ----
(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-ALREADY-MEMBER          (err u101))
(define-constant ERR-NOT-MEMBER              (err u102))
(define-constant ERR-PROPOSAL-NOT-FOUND      (err u103))
(define-constant ERR-PROPOSAL-EXPIRED        (err u104))
(define-constant ERR-PROPOSAL-ACTIVE         (err u105))
(define-constant ERR-ALREADY-VOTED           (err u106))
(define-constant ERR-ALREADY-EXECUTED        (err u107))
(define-constant ERR-INVALID-WEIGHT          (err u108))
(define-constant ERR-TRACK-NOT-FOUND         (err u109))
(define-constant ERR-GENRE-NOT-FOUND         (err u110))
(define-constant ERR-QUORUM-NOT-MET          (err u111))

;; ---- Proposal type identifiers ----
(define-constant PROPOSAL-ADD-ROTATION    u1)
(define-constant PROPOSAL-REMOVE-ROTATION u2)
(define-constant PROPOSAL-ADD-DISCOVERY   u3)
(define-constant PROPOSAL-REMOVE-DISCOVERY u4)
(define-constant PROPOSAL-GENRE-WEIGHT    u5)

;; ---- Governance parameters ----
;; ~1 day on Stacks (approximately 144 blocks per day)
(define-constant VOTING-PERIOD      u144)
;; Minimum total votes required for a valid result
(define-constant QUORUM-THRESHOLD   u10)
;; Minimum yes-vote percentage (out of 100) required to pass
(define-constant APPROVAL-THRESHOLD u60)

;; ---- Genre weight boundaries ----
(define-constant MIN-GENRE-WEIGHT u1)
(define-constant MAX-GENRE-WEIGHT u100)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var member-count   uint u0)
(define-data-var proposal-count uint u0)
(define-data-var track-count    uint u0)
(define-data-var genre-count    uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; ---- Members ----
(define-map members
  principal
  {
    joined-at:          uint,
    proposals-created:  uint,
    votes-cast:         uint,
    is-active:          bool
  }
)

;; ---- Governance proposals ----
(define-map proposals
  uint   ;; proposal-id
  {
    proposer:       principal,
    proposal-type:  uint,
    title:          (string-ascii 100),
    description:    (string-ascii 500),
    ;; Interpreted as track-id OR genre-id depending on proposal-type
    target-id:      uint,
    ;; For PROPOSAL-GENRE-WEIGHT: the requested new weight; unused otherwise
    target-value:   uint,
    created-at:     uint,
    end-block:      uint,
    yes-votes:      uint,
    no-votes:       uint,
    executed:       bool,
    passed:         bool
  }
)

;; ---- Vote ledger (prevents double-voting) ----
(define-map votes
  { proposal-id: uint, voter: principal }
  { support: bool, voted-at: uint }
)

;; ---- Track rotation pool ----
;; Tracks are registered here first; DAO vote activates them.
(define-map rotation-tracks
  uint   ;; track-id
  {
    title:      (string-ascii 100),
    artist:     (string-ascii 100),
    genre-id:   uint,
    added-at:   uint,
    added-by:   principal,
    play-count: uint,
    is-active:  bool
  }
)

;; ---- Discovery feed pool ----
(define-map discovery-tracks
  uint   ;; track-id
  {
    title:     (string-ascii 100),
    artist:    (string-ascii 100),
    genre-id:  uint,
    added-at:  uint,
    added-by:  principal,
    is-active: bool
  }
)

;; ---- Genre weight registry ----
(define-map genre-weights
  uint   ;; genre-id
  {
    name:         (string-ascii 50),
    weight:       uint,   ;; 1-100
    created-at:   uint,
    last-updated: uint
  }
)

;; ============================================================
;; Private Helpers
;; ============================================================

;; Returns true when the principal is an active DAO member.
(define-private (is-active-member (user principal))
  (match (map-get? members user)
    info (get is-active info)
    false
  )
)

;; Returns true when a proposal exists and its voting window is still open.
(define-private (proposal-voting-open (proposal-id uint))
  (match (map-get? proposals proposal-id)
    p (and
        (not (get executed p))
        (< stacks-block-height (get end-block p))
      )
    false
  )
)

;; Integer percentage: (yes * 100) / (yes + no). Returns 0 when no votes.
(define-private (approval-rate (yes uint) (no uint))
  (let ((total (+ yes no)))
    (if (is-eq total u0)
      u0
      (/ (* yes u100) total)
    )
  )
)

;; Apply on-chain state changes for a passed proposal.
;; Always returns (ok bool) - internal errors are suppressed so the
;; proposal's "executed" flag is never rolled back by a missing track/genre.
(define-private (apply-proposal-effects (proposal-id uint))
  (match (map-get? proposals proposal-id)
    p
      (let (
        (ptype    (get proposal-type p))
        (tid      (get target-id p))
        (tval     (get target-value p))
      )
        (if (is-eq ptype PROPOSAL-ADD-ROTATION)
          ;; Activate the rotation track
          (match (map-get? rotation-tracks tid)
            track (begin
              (map-set rotation-tracks tid (merge track { is-active: true }))
              (ok true)
            )
            (ok false)
          )
          (if (is-eq ptype PROPOSAL-REMOVE-ROTATION)
            ;; Deactivate the rotation track
            (match (map-get? rotation-tracks tid)
              track (begin
                (map-set rotation-tracks tid (merge track { is-active: false }))
                (ok true)
              )
              (ok false)
            )
            (if (is-eq ptype PROPOSAL-ADD-DISCOVERY)
              ;; Activate the discovery track
              (match (map-get? discovery-tracks tid)
                track (begin
                  (map-set discovery-tracks tid (merge track { is-active: true }))
                  (ok true)
                )
                (ok false)
              )
              (if (is-eq ptype PROPOSAL-REMOVE-DISCOVERY)
                ;; Deactivate the discovery track
                (match (map-get? discovery-tracks tid)
                  track (begin
                    (map-set discovery-tracks tid (merge track { is-active: false }))
                    (ok true)
                  )
                  (ok false)
                )
                (if (is-eq ptype PROPOSAL-GENRE-WEIGHT)
                  ;; Update genre weight
                  (match (map-get? genre-weights tid)
                    genre (begin
                      (map-set genre-weights tid (merge genre {
                        weight:       tval,
                        last-updated: stacks-block-height
                      }))
                      (ok true)
                    )
                    (ok false)
                  )
                  ;; Unknown proposal type - no-op
                  (ok false)
                )
              )
            )
          )
        )
      )
    ;; Proposal not found - no-op
    (ok false)
  )
)

;; Shared proposal creation logic used by every propose-* function.
(define-private (create-proposal
    (ptype       uint)
    (title       (string-ascii 100))
    (description (string-ascii 500))
    (target-id   uint)
    (target-val  uint))
  (let (
    (proposal-id (+ (var-get proposal-count) u1))
    (member-info (unwrap-panic (map-get? members tx-sender)))
  )
    (map-set proposals proposal-id {
      proposer:      tx-sender,
      proposal-type: ptype,
      title:         title,
      description:   description,
      target-id:     target-id,
      target-value:  target-val,
      created-at:    stacks-block-height,
      end-block:     (+ stacks-block-height VOTING-PERIOD),
      yes-votes:     u0,
      no-votes:      u0,
      executed:      false,
      passed:        false
    })
    (var-set proposal-count proposal-id)
    ;; Increment member's proposal counter
    (map-set members tx-sender (merge member-info {
      proposals-created: (+ (get proposals-created member-info) u1)
    }))
    (ok proposal-id)
  )
)

;; ============================================================
;; Public Functions - Membership
;; ============================================================

;; Join SetListDAO as a voting member.
(define-public (join-dao)
  (begin
    (asserts! (not (is-active-member tx-sender)) ERR-ALREADY-MEMBER)
    (map-set members tx-sender {
      joined-at:         stacks-block-height,
      proposals-created: u0,
      votes-cast:        u0,
      is-active:         true
    })
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

;; Voluntarily resign from SetListDAO.
(define-public (leave-dao)
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (map-set members tx-sender
      (merge (unwrap-panic (map-get? members tx-sender)) { is-active: false })
    )
    (var-set member-count
      (if (> (var-get member-count) u0)
        (- (var-get member-count) u1)
        u0
      )
    )
    (ok true)
  )
)

;; ============================================================
;; Public Functions - Genre Registry (owner only)
;; ============================================================

;; Register a new music genre with an initial weight.
;; Only the contract owner may call this to seed the genre registry.
(define-public (register-genre (name (string-ascii 50)) (initial-weight uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts!
      (and (>= initial-weight MIN-GENRE-WEIGHT) (<= initial-weight MAX-GENRE-WEIGHT))
      ERR-INVALID-WEIGHT
    )
    (let ((genre-id (+ (var-get genre-count) u1)))
      (map-set genre-weights genre-id {
        name:         name,
        weight:       initial-weight,
        created-at:   stacks-block-height,
        last-updated: stacks-block-height
      })
      (var-set genre-count genre-id)
      (ok genre-id)
    )
  )
)

;; ============================================================
;; Public Functions - Track Submission
;; ============================================================

;; Submit a track for consideration in the rotation pool.
;; The track starts inactive; a passed DAO vote activates it.
(define-public (submit-rotation-track
    (title    (string-ascii 100))
    (artist   (string-ascii 100))
    (genre-id uint))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? genre-weights genre-id)) ERR-GENRE-NOT-FOUND)
    (let ((track-id (+ (var-get track-count) u1)))
      (map-set rotation-tracks track-id {
        title:      title,
        artist:     artist,
        genre-id:   genre-id,
        added-at:   stacks-block-height,
        added-by:   tx-sender,
        play-count: u0,
        is-active:  false
      })
      (var-set track-count track-id)
      (ok track-id)
    )
  )
)

;; Submit a track for consideration in the discovery feed.
;; The track starts inactive; a passed DAO vote activates it.
(define-public (submit-discovery-track
    (title    (string-ascii 100))
    (artist   (string-ascii 100))
    (genre-id uint))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? genre-weights genre-id)) ERR-GENRE-NOT-FOUND)
    (let ((track-id (+ (var-get track-count) u1)))
      (map-set discovery-tracks track-id {
        title:     title,
        artist:    artist,
        genre-id:  genre-id,
        added-at:  stacks-block-height,
        added-by:  tx-sender,
        is-active: false
      })
      (var-set track-count track-id)
      (ok track-id)
    )
  )
)

;; Record a play event for an active rotation track.
;; Helps surface popularity data within the DAO.
(define-public (record-play (track-id uint))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (match (map-get? rotation-tracks track-id)
      track (begin
        (asserts! (get is-active track) ERR-TRACK-NOT-FOUND)
        (map-set rotation-tracks track-id
          (merge track { play-count: (+ (get play-count track) u1) })
        )
        (ok true)
      )
      ERR-TRACK-NOT-FOUND
    )
  )
)

;; ============================================================
;; Public Functions - Governance Proposals
;; ============================================================

;; Propose adding a track to the active rotation.
(define-public (propose-add-to-rotation
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500)))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? rotation-tracks track-id)) ERR-TRACK-NOT-FOUND)
    (create-proposal PROPOSAL-ADD-ROTATION title description track-id u0)
  )
)

;; Propose removing a track from the active rotation.
(define-public (propose-remove-from-rotation
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500)))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? rotation-tracks track-id)) ERR-TRACK-NOT-FOUND)
    (create-proposal PROPOSAL-REMOVE-ROTATION title description track-id u0)
  )
)

;; Propose adding a track to the discovery feed.
(define-public (propose-add-to-discovery
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500)))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? discovery-tracks track-id)) ERR-TRACK-NOT-FOUND)
    (create-proposal PROPOSAL-ADD-DISCOVERY title description track-id u0)
  )
)

;; Propose removing a track from the discovery feed.
(define-public (propose-remove-from-discovery
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500)))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? discovery-tracks track-id)) ERR-TRACK-NOT-FOUND)
    (create-proposal PROPOSAL-REMOVE-DISCOVERY title description track-id u0)
  )
)

;; Propose changing the weight of a genre (affects algorithmic feed ordering).
;; new-weight must be in [MIN-GENRE-WEIGHT, MAX-GENRE-WEIGHT].
(define-public (propose-genre-weight
    (genre-id    uint)
    (new-weight  uint)
    (title       (string-ascii 100))
    (description (string-ascii 500)))
  (begin
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? genre-weights genre-id)) ERR-GENRE-NOT-FOUND)
    (asserts!
      (and (>= new-weight MIN-GENRE-WEIGHT) (<= new-weight MAX-GENRE-WEIGHT))
      ERR-INVALID-WEIGHT
    )
    (create-proposal PROPOSAL-GENRE-WEIGHT title description genre-id new-weight)
  )
)

;; ============================================================
;; Public Functions - Voting
;; ============================================================

;; Cast a vote on an active proposal.
;; support = true  ->  YES
;; support = false ->  NO
(define-public (cast-vote (proposal-id uint) (support bool))
  (begin
    (asserts! (is-active-member tx-sender)                               ERR-NOT-MEMBER)
    (asserts! (is-some (map-get? proposals proposal-id))                 ERR-PROPOSAL-NOT-FOUND)
    (asserts! (proposal-voting-open proposal-id)                         ERR-PROPOSAL-EXPIRED)
    (asserts!
      (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      ERR-ALREADY-VOTED
    )
    (let (
      (proposal     (unwrap-panic (map-get? proposals proposal-id)))
      (member-info  (unwrap-panic (map-get? members tx-sender)))
    )
      ;; Record this vote
      (map-set votes { proposal-id: proposal-id, voter: tx-sender } {
        support:   support,
        voted-at:  stacks-block-height
      })
      ;; Tally yes or no
      (if support
        (map-set proposals proposal-id
          (merge proposal { yes-votes: (+ (get yes-votes proposal) u1) })
        )
        (map-set proposals proposal-id
          (merge proposal { no-votes: (+ (get no-votes proposal) u1) })
        )
      )
      ;; Increment member's vote counter
      (map-set members tx-sender
        (merge member-info { votes-cast: (+ (get votes-cast member-info) u1) })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; Public Functions - Proposal Execution
;; ============================================================

;; Finalize a proposal once its voting window has closed.
;; Checks quorum + approval threshold, marks the result, and
;; applies on-chain effects when the proposal passes.
;; Anyone may call this - it is fully permissionless.
(define-public (finalize-proposal (proposal-id uint))
  (begin
    (asserts! (is-some (map-get? proposals proposal-id)) ERR-PROPOSAL-NOT-FOUND)
    (let ((p (unwrap-panic (map-get? proposals proposal-id))))
      (asserts! (not (get executed p))           ERR-ALREADY-EXECUTED)
      (asserts! (>= stacks-block-height (get end-block p)) ERR-PROPOSAL-ACTIVE)
      (let (
        (yes        (get yes-votes p))
        (no         (get no-votes  p))
        (total      (+ yes no))
        (rate       (approval-rate yes no))
        (quorum-ok  (>= total QUORUM-THRESHOLD))
        (approved   (>= rate  APPROVAL-THRESHOLD))
        (passed     (and quorum-ok approved))
      )
        ;; Persist outcome - do this before effects so the flag is set
        ;; even if apply-proposal-effects encounters a missing record.
        (map-set proposals proposal-id
          (merge p { executed: true, passed: passed })
        )
        ;; Apply state changes if passed.
        ;; apply-proposal-effects always returns (ok bool), so unwrap-panic is safe.
        (if passed
          (begin
            (unwrap-panic (apply-proposal-effects proposal-id))
            (ok passed)
          )
          (ok passed)
        )
      )
    )
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

;; Membership
(define-read-only (get-member (user principal))
  (map-get? members user)
)

(define-read-only (get-is-member (user principal))
  (is-active-member user)
)

(define-read-only (get-member-count)
  (var-get member-count)
)

;; Proposals
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

;; Live status summary for a proposal
(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? proposals proposal-id)
    p (ok {
        is-active:    (and (not (get executed p)) (< stacks-block-height (get end-block p))),
        yes-votes:    (get yes-votes p),
        no-votes:     (get no-votes  p),
        total-votes:  (+ (get yes-votes p) (get no-votes p)),
        approval-pct: (approval-rate (get yes-votes p) (get no-votes p)),
        quorum-met:   (>= (+ (get yes-votes p) (get no-votes p)) QUORUM-THRESHOLD),
        executed:     (get executed p),
        passed:       (get passed   p)
      })
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; Votes
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Tracks
(define-read-only (get-rotation-track (track-id uint))
  (map-get? rotation-tracks track-id)
)

(define-read-only (get-discovery-track (track-id uint))
  (map-get? discovery-tracks track-id)
)

(define-read-only (get-track-count)
  (var-get track-count)
)

;; Genres
(define-read-only (get-genre (genre-id uint))
  (map-get? genre-weights genre-id)
)

(define-read-only (get-genre-count)
  (var-get genre-count)
)

;; Governance parameters (useful for front-ends)
(define-read-only (get-governance-params)
  {
    voting-period:      VOTING-PERIOD,
    quorum-threshold:   QUORUM-THRESHOLD,
    approval-threshold: APPROVAL-THRESHOLD,
    min-genre-weight:   MIN-GENRE-WEIGHT,
    max-genre-weight:   MAX-GENRE-WEIGHT
  }
)
