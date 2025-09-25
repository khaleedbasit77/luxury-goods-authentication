;; Luxury Goods Authentication System
;; Anti-counterfeiting system for luxury brands using blockchain provenance
;; Track luxury goods from manufacture to sale, preventing counterfeiting

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PRODUCT-NOT-FOUND (err u101))
(define-constant ERR-PRODUCT-EXISTS (err u102))
(define-constant ERR-INVALID-OWNER (err u103))
(define-constant ERR-TRANSFER-FAILED (err u104))
(define-constant ERR-INVALID-STATUS (err u105))
(define-constant ERR-INSUFFICIENT-FUNDS (err u106))

;; Product status constants
(define-constant STATUS-REGISTERED u1)
(define-constant STATUS-VERIFIED u2)
(define-constant STATUS-TRANSFERRED u3)
(define-constant STATUS-FLAGGED u4)

;; data maps and vars
;; Main product registry with comprehensive metadata
(define-map products
  { product-id: (string-ascii 64) }
  {
    name: (string-ascii 128),
    manufacturer: principal,
    manufacturing-date: uint,
    category: (string-ascii 64),
    description: (string-ascii 256),
    current-owner: principal,
    status: uint,
    registration-block: uint,
    last-updated: uint,
    serial-number: (string-ascii 128),
    authenticity-score: uint,
    transfer-count: uint
  }
)

;; Product ownership history for complete provenance tracking
(define-map ownership-history
  { product-id: (string-ascii 64), transfer-index: uint }
  {
    from-owner: principal,
    to-owner: principal,
    transfer-date: uint,
    transfer-price: (optional uint),
    verification-required: bool,
    notes: (string-ascii 256)
  }
)

;; Manufacturer registry for authorized producers
(define-map authorized-manufacturers
  { manufacturer: principal }
  {
    company-name: (string-ascii 128),
    registration-date: uint,
    active: bool,
    products-registered: uint,
    reputation-score: uint
  }
)

;; Authentication requests and verification status
(define-map authentication-requests
  { request-id: uint }
  {
    product-id: (string-ascii 64),
    requester: principal,
    request-date: uint,
    status: uint,
    verifier: (optional principal),
    verification-date: (optional uint),
    result: (optional bool)
  }
)

;; Product categories and their specific requirements
(define-map product-categories
  { category: (string-ascii 64) }
  {
    verification-required: bool,
    minimum-authenticity-score: uint,
    transfer-fee: uint,
    special-requirements: (string-ascii 256)
  }
)

;; Contract statistics and counters
(define-data-var total-products uint u0)
(define-data-var total-transfers uint u0)
(define-data-var total-manufacturers uint u0)
(define-data-var next-request-id uint u1)
(define-data-var contract-fees-collected uint u0)

;; private functions
;; Validate product ID format
(define-private (is-valid-product-id (product-id (string-ascii 64)))
  (and
    (>= (len product-id) u5)
    (<= (len product-id) u64)
  )
)

;; Calculate authenticity score based on various factors
(define-private (calculate-authenticity-score 
    (manufacturer principal)
    (category (string-ascii 64))
    (manufacturing-date uint))
  (let (
    (base-score u75)
    (manufacturer-bonus (match (map-get? authorized-manufacturers {manufacturer: manufacturer})
      manufacturer-data (get reputation-score manufacturer-data)
      u0))
    (category-bonus (if (is-eq category "luxury-handbags") u10
                    (if (is-eq category "luxury-watches") u15
                    (if (is-eq category "luxury-jewelry") u20 u5))))
  )
    (+ base-score (/ manufacturer-bonus u10) category-bonus)
  )
)

;; Verify manufacturer authorization
(define-private (is-authorized-manufacturer (manufacturer principal))
  (match (map-get? authorized-manufacturers {manufacturer: manufacturer})
    manufacturer-data (get active manufacturer-data)
    false
  )
)

;; Update manufacturer statistics
(define-private (update-manufacturer-stats (manufacturer principal))
  (match (map-get? authorized-manufacturers {manufacturer: manufacturer})
    current-data 
    (let (
      (new-score (+ (get reputation-score current-data) u1))
    )
      (map-set authorized-manufacturers
        {manufacturer: manufacturer}
        (merge current-data {
          products-registered: (+ (get products-registered current-data) u1),
          reputation-score: (if (<= new-score u100) new-score u100)
        })
      )
    )
    false
  )
)

;; Calculate transfer fee based on category and product value
(define-private (get-transfer-fee (category (string-ascii 64)))
  (match (map-get? product-categories {category: category})
    category-data (get transfer-fee category-data)
    u1000000 ;; Default fee: 1 STX
  )
)

;; Validate ownership transfer
(define-private (can-transfer-ownership (product-id (string-ascii 64)) (sender principal))
  (match (map-get? products {product-id: product-id})
    product (and
      (is-eq (get current-owner product) sender)
      (not (is-eq (get status product) STATUS-FLAGGED))
    )
    false
  )
)

;; public functions
;; Register a new manufacturer
(define-public (register-manufacturer 
    (company-name (string-ascii 128)))
  (let (
    (caller tx-sender)
  )
    (asserts! (is-none (map-get? authorized-manufacturers {manufacturer: caller})) ERR-PRODUCT-EXISTS)
    (map-set authorized-manufacturers
      {manufacturer: caller}
      {
        company-name: company-name,
        registration-date: stacks-block-height,
        active: true,
        products-registered: u0,
        reputation-score: u50
      }
    )
    (var-set total-manufacturers (+ (var-get total-manufacturers) u1))
    (ok true)
  )
)

;; Register a new luxury product
(define-public (register-product
    (product-id (string-ascii 64))
    (name (string-ascii 128))
    (category (string-ascii 64))
    (description (string-ascii 256))
    (serial-number (string-ascii 128)))
  (let (
    (caller tx-sender)
    (manufacturing-date stacks-block-height)
  )
    (asserts! (is-valid-product-id product-id) ERR-INVALID-STATUS)
    (asserts! (is-none (map-get? products {product-id: product-id})) ERR-PRODUCT-EXISTS)
    (asserts! (is-authorized-manufacturer caller) ERR-NOT-AUTHORIZED)
    
    (let (
      (authenticity-score (calculate-authenticity-score caller category manufacturing-date))
    )
      (map-set products
        {product-id: product-id}
        {
          name: name,
          manufacturer: caller,
          manufacturing-date: manufacturing-date,
          category: category,
          description: description,
          current-owner: caller,
          status: STATUS-REGISTERED,
          registration-block: stacks-block-height,
          last-updated: stacks-block-height,
          serial-number: serial-number,
          authenticity-score: authenticity-score,
          transfer-count: u0
        }
      )
      
      ;; Update manufacturer statistics
      (update-manufacturer-stats caller)
      (var-set total-products (+ (var-get total-products) u1))
      (ok product-id)
    )
  )
)

;; Verify product authenticity
(define-public (verify-authenticity (product-id (string-ascii 64)))
  (match (map-get? products {product-id: product-id})
    product (ok {
      authentic: (>= (get authenticity-score product) u70),
      authenticity-score: (get authenticity-score product),
      manufacturer: (get manufacturer product),
      status: (get status product),
      last-updated: (get last-updated product)
    })
    ERR-PRODUCT-NOT-FOUND
  )
)

;; Transfer product ownership
(define-public (transfer-ownership
    (product-id (string-ascii 64))
    (new-owner principal)
    (transfer-price (optional uint))
    (notes (string-ascii 256)))
  (let (
    (caller tx-sender)
    (transfer-fee (get-transfer-fee "default"))
  )
    (asserts! (can-transfer-ownership product-id caller) ERR-NOT-AUTHORIZED)
    
    (match (map-get? products {product-id: product-id})
      product
      (let (
        (transfer-index (get transfer-count product))
      )
        ;; Collect transfer fee
        (try! (stx-transfer? transfer-fee caller CONTRACT-OWNER))
        
        ;; Record ownership transfer history
        (map-set ownership-history
          {product-id: product-id, transfer-index: transfer-index}
          {
            from-owner: caller,
            to-owner: new-owner,
            transfer-date: stacks-block-height,
            transfer-price: transfer-price,
            verification-required: true,
            notes: notes
          }
        )
        
        ;; Update product ownership and status
        (map-set products
          {product-id: product-id}
          (merge product {
            current-owner: new-owner,
            status: STATUS-TRANSFERRED,
            last-updated: stacks-block-height,
            transfer-count: (+ transfer-index u1)
          })
        )
        
        (var-set total-transfers (+ (var-get total-transfers) u1))
        (var-set contract-fees-collected (+ (var-get contract-fees-collected) transfer-fee))
        (ok true)
      )
      ERR-PRODUCT-NOT-FOUND
    )
  )
)

;; Get complete product information
(define-public (get-product-info (product-id (string-ascii 64)))
  (ok (map-get? products {product-id: product-id}))
)

;; Get product ownership history
(define-public (get-ownership-history (product-id (string-ascii 64)) (transfer-index uint))
  (ok (map-get? ownership-history {product-id: product-id, transfer-index: transfer-index}))
)

;; Update product status (authorized personnel only)
(define-public (update-product-status
    (product-id (string-ascii 64))
    (new-status uint))
  (let (
    (caller tx-sender)
  )
    (asserts! (is-eq caller CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status u4) ERR-INVALID-STATUS)
    
    (match (map-get? products {product-id: product-id})
      product
      (begin
        (map-set products
          {product-id: product-id}
          (merge product {
            status: new-status,
            last-updated: stacks-block-height
          })
        )
        (ok true)
      )
      ERR-PRODUCT-NOT-FOUND
    )
  )
)

;; Request authentication verification
(define-public (request-authentication
    (product-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (request-id (var-get next-request-id))
  )
    (asserts! (is-some (map-get? products {product-id: product-id})) ERR-PRODUCT-NOT-FOUND)
    
    (map-set authentication-requests
      {request-id: request-id}
      {
        product-id: product-id,
        requester: caller,
        request-date: stacks-block-height,
        status: u1, ;; Pending
        verifier: none,
        verification-date: none,
        result: none
      }
    )
    
    (var-set next-request-id (+ request-id u1))
    (ok request-id)
  )
)

;; Get current owner of a product
(define-read-only (get-product-owner (product-id (string-ascii 64)))
  (match (map-get? products {product-id: product-id})
    product (some (get current-owner product))
    none
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-products: (var-get total-products),
    total-transfers: (var-get total-transfers),
    total-manufacturers: (var-get total-manufacturers),
    fees-collected: (var-get contract-fees-collected)
  }
)

;; Check if manufacturer is authorized
(define-read-only (is-manufacturer-authorized (manufacturer principal))
  (is-authorized-manufacturer manufacturer)
)

;; Get manufacturer information
(define-read-only (get-manufacturer-info (manufacturer principal))
  (map-get? authorized-manufacturers {manufacturer: manufacturer})
)
