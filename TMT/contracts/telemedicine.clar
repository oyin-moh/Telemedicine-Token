;; Telemedicine Token Smart Contract
;; A comprehensive token system for telemedicine services

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INSUFFICIENT_BALANCE (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_USER_NOT_FOUND (err u103))
(define-constant ERR_APPOINTMENT_NOT_FOUND (err u104))
(define-constant ERR_APPOINTMENT_ALREADY_COMPLETED (err u105))
(define-constant ERR_INVALID_ROLE (err u106))
(define-constant ERR_ALREADY_REGISTERED (err u107))
(define-constant ERR_INVALID_PRINCIPAL (err u108))

;; Token Configuration
(define-fungible-token telemedicine-token)
(define-constant TOKEN_NAME "Telemedicine Token")
(define-constant TOKEN_SYMBOL "TMT")
(define-constant TOKEN_DECIMALS u6)
(define-constant TOTAL_SUPPLY u1000000000000) ;; 1M tokens with 6 decimals

;; Data Variables
(define-data-var contract-owner principal CONTRACT_OWNER)
(define-data-var token-uri (optional (string-utf8 256)) none)
(define-data-var appointment-counter uint u0)

;; Data Maps
(define-map user-profiles principal {
    role: (string-ascii 10),
    reputation: uint,
    total-appointments: uint,
    is-verified: bool,
    registration-block: uint
})

(define-map appointments uint {
    patient: principal,
    doctor: principal,
    cost: uint,
    status: (string-ascii 20),
    created-at: uint,
    completed-at: (optional uint),
    rating: (optional uint)
})

(define-map doctor-rates principal uint)
(define-map escrow-funds uint uint)

;; Initialize contract
(begin
    (try! (ft-mint? telemedicine-token TOTAL_SUPPLY CONTRACT_OWNER))
)

;; Read-only functions
(define-read-only (get-name)
    (ok TOKEN_NAME)
)

(define-read-only (get-symbol)
    (ok TOKEN_SYMBOL)
)

(define-read-only (get-decimals)
    (ok TOKEN_DECIMALS)
)

(define-read-only (get-total-supply)
    (ok (ft-get-supply telemedicine-token))
)

(define-read-only (get-balance (account principal))
    (ok (ft-get-balance telemedicine-token account))
)

(define-read-only (get-token-uri)
    (ok (var-get token-uri))
)

(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles user)
)

(define-read-only (get-appointment (appointment-id uint))
    (map-get? appointments appointment-id)
)

(define-read-only (get-doctor-rate (doctor principal))
    (default-to u0 (map-get? doctor-rates doctor))
)

(define-read-only (is-contract-owner (user principal))
    (is-eq user (var-get contract-owner))
)

;; Private validation functions
(define-private (is-valid-principal (user principal))
    (not (is-eq user 'SP000000000000000000002Q6VF78))
)

(define-private (validate-amount (amount uint))
    (> amount u0)
)

;; Public functions

;; User registration
(define-public (register-user (role (string-ascii 10)))
    (let ((user tx-sender))
        (asserts! (is-valid-principal user) ERR_INVALID_PRINCIPAL)
        (asserts! (or (is-eq role "patient") (is-eq role "doctor")) ERR_INVALID_ROLE)
        (asserts! (is-none (map-get? user-profiles user)) ERR_ALREADY_REGISTERED)
        (ok (map-set user-profiles user {
            role: role,
            reputation: u100,
            total-appointments: u0,
            is-verified: false,
            registration-block: block-height
        }))
    )
)

;; Added input validation for sender and recipient principals
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
    (begin
        (asserts! (is-valid-principal sender) ERR_INVALID_PRINCIPAL)
        (asserts! (is-valid-principal recipient) ERR_INVALID_PRINCIPAL)
        (asserts! (validate-amount amount) ERR_INVALID_AMOUNT)
        (asserts! (is-eq tx-sender sender) ERR_UNAUTHORIZED)
        (ft-transfer? telemedicine-token amount sender recipient)
    )
)

;; Added input validation for recipient principal
(define-public (mint (amount uint) (recipient principal))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-valid-principal recipient) ERR_INVALID_PRINCIPAL)
        (asserts! (validate-amount amount) ERR_INVALID_AMOUNT)
        (ft-mint? telemedicine-token amount recipient)
    )
)

;; Set doctor consultation rate
(define-public (set-consultation-rate (rate uint))
    (let ((user-profile (unwrap! (map-get? user-profiles tx-sender) ERR_USER_NOT_FOUND)))
        (asserts! (is-eq (get role user-profile) "doctor") ERR_UNAUTHORIZED)
        (asserts! (validate-amount rate) ERR_INVALID_AMOUNT)
        (ok (map-set doctor-rates tx-sender rate))
    )
)

;; Book appointment
(define-public (book-appointment (doctor principal))
    (let (
        (patient tx-sender)
        (appointment-id (+ (var-get appointment-counter) u1))
        (consultation-rate (get-doctor-rate doctor))
        (patient-profile (unwrap! (map-get? user-profiles patient) ERR_USER_NOT_FOUND))
        (doctor-profile (unwrap! (map-get? user-profiles doctor) ERR_USER_NOT_FOUND))
    )
        (asserts! (is-valid-principal doctor) ERR_INVALID_PRINCIPAL)
        (asserts! (is-eq (get role patient-profile) "patient") ERR_UNAUTHORIZED)
        (asserts! (is-eq (get role doctor-profile) "doctor") ERR_UNAUTHORIZED)
        (asserts! (validate-amount consultation-rate) ERR_INVALID_AMOUNT)
        (asserts! (>= (ft-get-balance telemedicine-token patient) consultation-rate) ERR_INSUFFICIENT_BALANCE)
        
        ;; Transfer tokens to escrow
        (try! (ft-transfer? telemedicine-token consultation-rate patient (as-contract tx-sender)))
        (map-set escrow-funds appointment-id consultation-rate)
        
        ;; Create appointment
        (map-set appointments appointment-id {
            patient: patient,
            doctor: doctor,
            cost: consultation-rate,
            status: "booked",
            created-at: block-height,
            completed-at: none,
            rating: none
        })
        
        (var-set appointment-counter appointment-id)
        (ok appointment-id)
    )
)

;; Complete appointment (doctor only)
(define-public (complete-appointment (appointment-id uint))
    (let (
        (appointment (unwrap! (map-get? appointments appointment-id) ERR_APPOINTMENT_NOT_FOUND))
        (escrow-amount (unwrap! (map-get? escrow-funds appointment-id) ERR_APPOINTMENT_NOT_FOUND))
    )
        (asserts! (> appointment-id u0) ERR_INVALID_AMOUNT)
        (asserts! (is-eq tx-sender (get doctor appointment)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status appointment) "booked") ERR_APPOINTMENT_ALREADY_COMPLETED)
        
        ;; Release payment to doctor
        (try! (as-contract (ft-transfer? telemedicine-token escrow-amount tx-sender (get doctor appointment))))
        
        ;; Update appointment status
        (map-set appointments appointment-id (merge appointment {
            status: "completed",
            completed-at: (some block-height)
        }))
        
        ;; Update user stats
        (update-user-stats (get patient appointment) (get doctor appointment))
        
        ;; Remove from escrow
        (map-delete escrow-funds appointment-id)
        (ok true)
    )
)

;; Rate appointment (patient only)
(define-public (rate-appointment (appointment-id uint) (rating uint))
    (let ((appointment (unwrap! (map-get? appointments appointment-id) ERR_APPOINTMENT_NOT_FOUND)))
        (asserts! (> appointment-id u0) ERR_INVALID_AMOUNT)
        (asserts! (is-eq tx-sender (get patient appointment)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status appointment) "completed") ERR_UNAUTHORIZED)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_AMOUNT)
        
        (map-set appointments appointment-id (merge appointment {
            rating: (some rating)
        }))
        
        ;; Update doctor reputation
        (update-doctor-reputation (get doctor appointment) rating)
        (ok true)
    )
)

;; Added input validation for user principal
(define-public (verify-user (user principal))
    (let ((user-profile (unwrap! (map-get? user-profiles user) ERR_USER_NOT_FOUND)))
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-valid-principal user) ERR_INVALID_PRINCIPAL)
        (ok (map-set user-profiles user (merge user-profile {
            is-verified: true
        })))
    )
)

;; Added input validation for appointment-id
(define-public (emergency-withdraw (appointment-id uint))
    (let (
        (appointment (unwrap! (map-get? appointments appointment-id) ERR_APPOINTMENT_NOT_FOUND))
        (escrow-amount (unwrap! (map-get? escrow-funds appointment-id) ERR_APPOINTMENT_NOT_FOUND))
    )
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (asserts! (> appointment-id u0) ERR_INVALID_AMOUNT)
        
        ;; Return funds to patient
        (try! (as-contract (ft-transfer? telemedicine-token escrow-amount tx-sender (get patient appointment))))
        
        ;; Update appointment status
        (map-set appointments appointment-id (merge appointment {
            status: "cancelled"
        }))
        
        (map-delete escrow-funds appointment-id)
        (ok true)
    )
)

;; Added input validation for URI string
(define-public (set-token-uri (uri (string-utf8 256)))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (asserts! (> (len uri) u0) ERR_INVALID_AMOUNT)
        (ok (var-set token-uri (some uri)))
    )
)

;; Private functions
(define-private (update-user-stats (patient principal) (doctor principal))
    (let (
        (patient-profile (unwrap-panic (map-get? user-profiles patient)))
        (doctor-profile (unwrap-panic (map-get? user-profiles doctor)))
    )
        (map-set user-profiles patient (merge patient-profile {
            total-appointments: (+ (get total-appointments patient-profile) u1)
        }))
        (map-set user-profiles doctor (merge doctor-profile {
            total-appointments: (+ (get total-appointments doctor-profile) u1)
        }))
    )
)

(define-private (update-doctor-reputation (doctor principal) (rating uint))
    (let ((doctor-profile (unwrap-panic (map-get? user-profiles doctor))))
        (map-set user-profiles doctor (merge doctor-profile {
            reputation: (calculate-new-reputation (get reputation doctor-profile) (get total-appointments doctor-profile) rating)
        }))
    )
)

(define-private (calculate-new-reputation (current-rep uint) (total-appointments uint) (new-rating uint))
    (if (is-eq total-appointments u0)
        (* new-rating u20)
        (/ (+ (* current-rep total-appointments) (* new-rating u20)) (+ total-appointments u1))
    )
)
