;; Bug Bounty Payout Automation Smart Contract
;; This contract automates the process of bug bounty submissions, validation, and payouts

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_SEVERITY (err u101))
(define-constant ERR_INSUFFICIENT_FUNDS (err u102))
(define-constant ERR_REPORT_NOT_FOUND (err u103))
(define-constant ERR_REPORT_ALREADY_PAID (err u104))
(define-constant ERR_REPORT_ALREADY_EXISTS (err u105))
(define-constant ERR_INVALID_STATUS (err u106))
(define-constant ERR_VOTING_PERIOD_EXPIRED (err u107))
(define-constant ERR_ALREADY_VOTED (err u108))
(define-constant ERR_INVALID_VOTE (err u109))
(define-constant ERR_MINIMUM_STAKE_NOT_MET (err u110))
(define-constant ERR_INVALID_AMOUNT (err u111))
(define-constant ERR_INVALID_INPUT (err u112))

;; Data Variables
(define-data-var report-counter uint u0)
(define-data-var contract-paused bool false)
(define-data-var minimum-validator-stake uint u1000000) ;; 1 STX minimum stake
(define-data-var voting-period uint u144) ;; ~24 hours in blocks
(define-data-var consensus-threshold uint u60) ;; 60% consensus required

;; Bug severity levels and their corresponding payouts (in microSTX)
(define-map severity-payouts uint uint)

;; Bug report structure
(define-map bug-reports uint {
    reporter: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    severity: uint,
    status: uint, ;; 0: submitted, 1: under-review, 2: approved, 3: rejected, 4: paid
    submission-block: uint,
    payout-amount: uint,
    validator-votes: uint,
    total-votes: uint,
    payment-tx: (optional uint)
})

;; Validator registry
(define-map validators principal {
    stake: uint,
    reputation-score: uint,
    total-validations: uint,
    successful-validations: uint,
    is-active: bool
})

;; Voting records for each report
(define-map report-votes {report-id: uint, validator: principal} {
    vote: uint, ;; 1: approve, 2: reject
    block-height: uint
})

;; Reporter reputation system
(define-map reporter-reputation principal {
    total-reports: uint,
    valid-reports: uint,
    reputation-score: uint,
    total-earnings: uint
})

;; Contract treasury tracking
(define-data-var total-treasury uint u0)
(define-data-var total-paid-out uint u0)

;; Events (using print statements for logging)
(define-private (log-event (event-type (string-ascii 50)) (data (string-ascii 200)))
    (print {event: event-type, data: data, block-height: stacks-block-height})
)

;; Initialize severity payouts
(define-private (init-severity-payouts)
    (begin
        (map-set severity-payouts u1 u100000000) ;; Critical: 100 STX
        (map-set severity-payouts u2 u50000000)  ;; High: 50 STX
        (map-set severity-payouts u3 u25000000)  ;; Medium: 25 STX
        (map-set severity-payouts u4 u10000000)  ;; Low: 10 STX
        (map-set severity-payouts u5 u5000000)   ;; Informational: 5 STX
    )
)

;; Constructor-like function (call once after deployment)
(define-public (initialize-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (init-severity-payouts)
        (ok true)
    )
)

;; Fund the contract treasury
(define-public (fund-treasury (amount uint))
    (let ((current-treasury (var-get total-treasury)))
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set total-treasury (+ current-treasury amount))
        (log-event "treasury-funded" (string-join (list "amount:" (uint-to-ascii amount)) ""))
        (ok amount)
    )
)

;; Register as a validator
(define-public (register-validator (stake-amount uint))
    (let ((current-stake (get stake (default-to {stake: u0, reputation-score: u100, total-validations: u0, successful-validations: u0, is-active: false} 
                                               (map-get? validators tx-sender)))))
        (asserts! (> stake-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (>= stake-amount (var-get minimum-validator-stake)) ERR_MINIMUM_STAKE_NOT_MET)
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Update validator record
        (map-set validators tx-sender {
            stake: (+ current-stake stake-amount),
            reputation-score: u100,
            total-validations: u0,
            successful-validations: u0,
            is-active: true
        })
        
        (log-event "validator-registered" (string-join (list "validator:" (principal-to-string tx-sender)) ""))
        (ok true)
    )
)

;; Submit a bug report
(define-public (submit-bug-report (title (string-ascii 100)) (description (string-ascii 500)) (severity uint))
    (let ((report-id (+ (var-get report-counter) u1))
          (payout-amount (default-to u0 (map-get? severity-payouts severity))))
        
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (asserts! (and (>= severity u1) (<= severity u5)) ERR_INVALID_SEVERITY)
        (asserts! (> (len title) u0) ERR_INVALID_INPUT)
        (asserts! (> (len description) u0) ERR_INVALID_INPUT)
        (asserts! (> payout-amount u0) ERR_INVALID_SEVERITY)
        
        ;; Create bug report
        (map-set bug-reports report-id {
            reporter: tx-sender,
            title: title,
            description: description,
            severity: severity,
            status: u0,
            submission-block: stacks-block-height,
            payout-amount: payout-amount,
            validator-votes: u0,
            total-votes: u0,
            payment-tx: none
        })
        
        ;; Update counter
        (var-set report-counter report-id)
        
        ;; Update reporter stats - unwrap the result since we know it won't fail
        (unwrap-panic (update-reporter-stats tx-sender u1 u0 u0))
        
        (log-event "bug-report-submitted" (string-join (list "id:" (uint-to-ascii report-id)) ""))
        (ok report-id)
    )
)

;; Vote on a bug report (validators only)
(define-public (vote-on-report (report-id uint) (vote uint))
    (let ((report (unwrap! (map-get? bug-reports report-id) ERR_REPORT_NOT_FOUND))
          (validator (unwrap! (map-get? validators tx-sender) ERR_UNAUTHORIZED))
          (voting-deadline (+ (get submission-block report) (var-get voting-period))))
        
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (asserts! (get is-active validator) ERR_UNAUTHORIZED)
        (asserts! (<= stacks-block-height voting-deadline) ERR_VOTING_PERIOD_EXPIRED)
        (asserts! (is-eq (get status report) u0) ERR_INVALID_STATUS)
        (asserts! (or (is-eq vote u1) (is-eq vote u2)) ERR_INVALID_VOTE)
        (asserts! (is-none (map-get? report-votes {report-id: report-id, validator: tx-sender})) ERR_ALREADY_VOTED)
        
        ;; Record the vote
        (map-set report-votes {report-id: report-id, validator: tx-sender} {
            vote: vote,
            block-height: stacks-block-height
        })
        
        ;; Update report vote counts
        (let ((new-votes (+ (get total-votes report) u1))
              (new-approvals (if (is-eq vote u1) (+ (get validator-votes report) u1) (get validator-votes report))))
            
            (map-set bug-reports report-id (merge report {
                validator-votes: new-approvals,
                total-votes: new-votes,
                status: u1
            }))
            
            ;; Check if consensus is reached
            (try! (check-consensus report-id))
        )
        
        (log-event "vote-cast" (string-join (list "report:" (uint-to-ascii report-id)) ""))
        (ok true)
    )
)

;; Check if consensus is reached and process accordingly
(define-private (check-consensus (report-id uint))
    (let ((report (unwrap! (map-get? bug-reports report-id) ERR_REPORT_NOT_FOUND)))
        (if (>= (get total-votes report) u3) ;; Minimum 3 votes required
            (let ((approval-percentage (* (/ (get validator-votes report) (get total-votes report)) u100)))
                (if (>= approval-percentage (var-get consensus-threshold))
                    (begin
                        ;; Approve and process payout
                        (try! (process-payout report-id))
                        (ok true)
                    )
                    (if (< approval-percentage u40) ;; Less than 40% approval = reject
                        (begin
                            (map-set bug-reports report-id (merge report {status: u3}))
                            (log-event "report-rejected" (uint-to-ascii report-id))
                            (ok true)
                        )
                        (ok false) ;; Continue voting
                    )
                )
            )
            (ok false) ;; Not enough votes yet
        )
    )
)

;; Process payout for approved bug report
(define-private (process-payout (report-id uint))
    (let ((report (unwrap! (map-get? bug-reports report-id) ERR_REPORT_NOT_FOUND))
          (payout-amount (get payout-amount report))
          (reporter (get reporter report)))
        
        (asserts! (>= (var-get total-treasury) payout-amount) ERR_INSUFFICIENT_FUNDS)
        
        ;; Transfer payout to reporter
        (try! (as-contract (stx-transfer? payout-amount tx-sender reporter)))
        
        ;; Update contract state
        (var-set total-treasury (- (var-get total-treasury) payout-amount))
        (var-set total-paid-out (+ (var-get total-paid-out) payout-amount))
        
        ;; Update report status
        (map-set bug-reports report-id (merge report {
            status: u4,
            payment-tx: (some stacks-block-height)
        }))
        
        ;; Update reporter reputation
        (unwrap-panic (update-reporter-stats reporter u0 u1 payout-amount))
        
        ;; Reward validators who voted correctly
        (try! (reward-validators report-id))
        
        (log-event "payout-processed" (string-join (list "report:" (uint-to-ascii report-id)) ""))
        (ok true)
    )
)

;; Reward validators who voted correctly
(define-private (reward-validators (report-id uint))
    (let ((report (unwrap! (map-get? bug-reports report-id) ERR_REPORT_NOT_FOUND)))
        ;; This would iterate through all validators who voted correctly
        ;; For simplicity, we'll just log the event
        (log-event "validators-rewarded" (uint-to-ascii report-id))
        (ok true)
    )
)

;; Update reporter reputation statistics
(define-private (update-reporter-stats (reporter principal) (new-reports uint) (valid-reports uint) (earnings uint))
    (let ((current-stats (default-to {total-reports: u0, valid-reports: u0, reputation-score: u100, total-earnings: u0} 
                                   (map-get? reporter-reputation reporter))))
        (map-set reporter-reputation reporter {
            total-reports: (+ (get total-reports current-stats) new-reports),
            valid-reports: (+ (get valid-reports current-stats) valid-reports),
            reputation-score: (calculate-reputation-score 
                              (+ (get total-reports current-stats) new-reports)
                              (+ (get valid-reports current-stats) valid-reports)),
            total-earnings: (+ (get total-earnings current-stats) earnings)
        })
        (ok true)
    )
)

;; Utility functions for min/max since they're not built-in
(define-private (min (a uint) (b uint))
    (if (<= a b) a b)
)

(define-private (max (a uint) (b uint))
    (if (>= a b) a b)
)

;; Calculate reputation score based on success rate
(define-private (calculate-reputation-score (total uint) (valid uint))
    (if (is-eq total u0)
        u100
        (min u1000 (max u0 (+ u50 (* (/ (* valid u100) total) u50))))
    )
)

;; Admin functions
(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set contract-paused true)
        (log-event "contract-paused" "admin-action")
        (ok true)
    )
)

(define-public (unpause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set contract-paused false)
        (log-event "contract-unpaused" "admin-action")
        (ok true)
    )
)

(define-public (update-severity-payout (severity uint) (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (and (>= severity u1) (<= severity u5)) ERR_INVALID_SEVERITY)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (map-set severity-payouts severity amount)
        (log-event "payout-updated" (string-join (list "severity:" (uint-to-ascii severity)) ""))
        (ok true)
    )
)

(define-public (update-voting-period (blocks uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> blocks u0) ERR_INVALID_AMOUNT)
        (var-set voting-period blocks)
        (log-event "voting-period-updated" (uint-to-ascii blocks))
        (ok true)
    )
)

(define-public (emergency-withdraw (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount (var-get total-treasury)) ERR_INSUFFICIENT_FUNDS)
        (try! (as-contract (stx-transfer? amount tx-sender CONTRACT_OWNER)))
        (var-set total-treasury (- (var-get total-treasury) amount))
        (log-event "emergency-withdrawal" (uint-to-ascii amount))
        (ok true)
    )
)

;; Read-only functions
(define-read-only (get-bug-report (report-id uint))
    (map-get? bug-reports report-id)
)

(define-read-only (get-validator-info (validator principal))
    (map-get? validators validator)
)

(define-read-only (get-reporter-reputation (reporter principal))
    (map-get? reporter-reputation reporter)
)

(define-read-only (get-severity-payout (severity uint))
    (map-get? severity-payouts severity)
)

(define-read-only (get-contract-stats)
    {
        total-reports: (var-get report-counter),
        treasury-balance: (var-get total-treasury),
        total-paid-out: (var-get total-paid-out),
        is-paused: (var-get contract-paused),
        voting-period: (var-get voting-period),
        consensus-threshold: (var-get consensus-threshold)
    }
)

(define-read-only (get-vote (report-id uint) (validator principal))
    (map-get? report-votes {report-id: report-id, validator: validator})
)

;; Utility function to convert uint to string (simplified)
(define-private (uint-to-ascii (value uint))
    ;; This is a simplified version - in practice you'd want a more robust implementation
    (if (<= value u9)
        (unwrap-panic (element-at "0123456789" value))
        "multi-digit"
    )
)

;; Utility function to convert principal to string representation
(define-private (principal-to-string (p principal))
    ;; Simplified - returns a placeholder
    "principal-address"
)

;; Helper function for string joining (replaces the conflicting concat function)
(define-private (string-join (parts (list 2 (string-ascii 100))) (separator (string-ascii 1)))
    ;; Simplified string joining - in practice you'd implement proper concatenation
    (unwrap-panic (element-at parts u0))
)