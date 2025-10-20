# RecurBill

A decentralized recurring payment protocol built on the Stacks blockchain that enables merchants to create subscription plans with flexible billing cycles, automated payment processing, grace periods, and intelligent dunning management for failed payments.

## Overview

RecurBill provides a trustless infrastructure for subscription-based services on Stacks. The protocol handles recurring payments automatically while giving subscribers full control over their subscriptions. It includes sophisticated payment failure handling with configurable retry mechanisms and grace periods to ensure service continuity.

## Features

- **Flexible Subscription Plans**: Merchants can create customizable subscription plans with variable pricing, billing cycles, and payment terms
- **Automated Payment Processing**: Recurring payments are processed on-chain according to the configured billing cycle
- **Multiple Billing Cycles**: Support for daily, weekly, monthly, and yearly billing cycles, or custom intervals
- **Grace Period Management**: Configurable grace periods allow temporary payment failures without immediate service disruption
- **Intelligent Dunning System**: Automatic retry mechanism for failed payments with configurable retry attempts
- **Payment History Tracking**: Complete on-chain audit trail of all payment transactions
- **Subscription Status Management**: Track subscription states (active, suspended, cancelled)
- **Merchant Controls**: Update plans, set retry limits, and manage subscription terms
- **Subscriber Controls**: Cancel subscriptions at any time with full autonomy

## Technical Specifications

### Blockchain Details
- **Blockchain**: Stacks
- **Language**: Clarity (Version 3)
- **Contract Name**: RecurBill
- **Token**: STX (Stacks native token)

### Billing Cycle Constants
The contract defines standard billing cycles measured in Stacks blocks (approximately 10 minutes per block):

- **Daily**: 144 blocks (~24 hours)
- **Weekly**: 1,008 blocks (~7 days)
- **Monthly**: 4,320 blocks (~30 days)
- **Yearly**: 52,560 blocks (~365 days)

Custom billing cycles can be specified when creating subscription plans.

### Data Structures

#### Subscription Plans
Merchants create plans with the following attributes:
- Plan ID (unique identifier)
- Merchant address
- Plan name (up to 50 ASCII characters)
- Payment amount (in microSTX)
- Billing cycle (in blocks)
- Grace period (in blocks)
- Maximum retry attempts (capped at 10)
- Active status (boolean)

#### Subscriptions
Individual customer subscriptions include:
- Subscription ID (unique identifier)
- Associated plan ID
- Subscriber address
- Merchant address
- Start block height
- Next payment block height
- Payment amount
- Billing cycle
- Grace period
- Status (active, suspended, cancelled)
- Failed payment counter
- Maximum retries allowed
- Last successful payment block

#### Payment History
Each payment attempt is recorded with:
- Subscription ID
- Payment index
- Amount
- Block height
- Status (success, failed, retry)
- Subscriber and merchant addresses

#### Dunning Status
Failed payment tracking includes:
- Retry count
- Last retry block
- Next scheduled retry block
- Grace period flag

## Installation

### Prerequisites

1. **Clarinet**: Install the Clarinet CLI tool for Clarity smart contract development
```bash
# macOS
brew install clarinet

# Other platforms
# Visit: https://github.com/hirosystems/clarinet
```

2. **Stacks Wallet**: Set up a Stacks wallet for deployment and testing

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd RecurBill
```

2. Navigate to the contract directory:
```bash
cd RecurBill_contract
```

3. Verify the installation:
```bash
clarinet check
```

4. Run tests (if available):
```bash
clarinet test
```

## Usage Examples

### For Merchants

#### Creating a Subscription Plan

```clarity
;; Create a monthly subscription plan for 50 STX with 3-day grace period
(contract-call? .RecurBill create-subscription-plan
    "Premium Monthly Plan"  ;; Plan name
    u50000000               ;; 50 STX in microSTX
    u4320                   ;; Monthly billing cycle (30 days)
    u432                    ;; Grace period (3 days)
    u3                      ;; Maximum 3 retry attempts
)
;; Returns: (ok u0) - Plan ID 0
```

#### Updating a Subscription Plan

```clarity
;; Update plan pricing and parameters
(contract-call? .RecurBill update-plan
    u0                      ;; Plan ID
    "Premium Monthly Plan"  ;; Updated name
    u60000000               ;; New price: 60 STX
    u4320                   ;; Billing cycle
    u432                    ;; Grace period
    u5                      ;; Increased retry attempts
    true                    ;; Keep plan active
)
```

### For Subscribers

#### Subscribing to a Plan

```clarity
;; Subscribe to plan ID 0
;; This makes the initial payment and activates the subscription
(contract-call? .RecurBill subscribe u0)
;; Returns: (ok u0) - Subscription ID 0
```

#### Canceling a Subscription

```clarity
;; Cancel subscription ID 0
(contract-call? .RecurBill cancel-subscription u0)
;; Returns: (ok true)
```

### Payment Processing

#### Processing a Recurring Payment

```clarity
;; Process the next payment for subscription ID 0
;; Can be called by anyone when payment is due
(contract-call? .RecurBill process-payment u0)
;; Returns: (ok true) if successful, (ok false) if failed
```

#### Retrying a Failed Payment

```clarity
;; Retry a failed payment during grace period
(contract-call? .RecurBill retry-payment u0)
;; Returns: (ok true) if successful, (ok false) if failed
```

### Read-Only Functions

#### Get Subscription Plan Details

```clarity
(contract-call? .RecurBill get-plan u0)
```

#### Get Subscription Details

```clarity
(contract-call? .RecurBill get-subscription u0)
```

#### Check Payment Status

```clarity
;; Check if a payment is due
(contract-call? .RecurBill is-payment-due u0)

;; Get payment count for a subscription
(contract-call? .RecurBill get-payment-count u0)

;; Get specific payment history entry
(contract-call? .RecurBill get-payment u0 u5)  ;; Subscription 0, payment index 5
```

#### Get Dunning Status

```clarity
(contract-call? .RecurBill get-dunning-status u0)
```

## Contract Functions Documentation

### Public Functions

#### create-subscription-plan
Creates a new subscription plan.

**Parameters:**
- `name` (string-ascii 50): Plan name
- `amount` (uint): Payment amount in microSTX
- `billing-cycle` (uint): Billing interval in blocks
- `grace-period` (uint): Grace period in blocks
- `max-retries` (uint): Maximum retry attempts (max 10)

**Returns:** `(ok plan-id)` on success

**Errors:**
- `err-invalid-params` (u104): Invalid parameters (amount must be > 0, cycle > 0, retries <= 10)

---

#### subscribe
Subscribe to an existing plan and make the initial payment.

**Parameters:**
- `plan-id` (uint): ID of the subscription plan

**Returns:** `(ok subscription-id)` on success

**Errors:**
- `err-not-found` (u101): Plan not found
- `err-subscription-inactive` (u105): Plan is inactive
- STX transfer errors if payment fails

---

#### process-payment
Process a recurring payment for an active subscription.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:**
- `(ok true)` if payment successful
- `(ok false)` if payment failed (dunning initiated)

**Errors:**
- `err-not-found` (u101): Subscription not found
- `err-subscription-inactive` (u105): Subscription not active
- `err-invalid-params` (u104): Payment not yet due

---

#### cancel-subscription
Cancel an active subscription. Only the subscriber can cancel.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:** `(ok true)` on success

**Errors:**
- `err-not-found` (u101): Subscription not found
- `err-unauthorized` (u102): Caller is not the subscriber
- `err-subscription-cancelled` (u109): Already cancelled

---

#### retry-payment
Retry a failed payment during the grace period.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:**
- `(ok true)` if retry successful
- `(ok false)` if retry failed or max retries reached

**Errors:**
- `err-not-found` (u101): Subscription or dunning status not found
- `err-invalid-params` (u104): Not yet time for retry or max retries exceeded
- `err-grace-period-active` (u108): Grace period condition not met

---

#### update-plan
Update an existing subscription plan. Only the merchant who created the plan can update it.

**Parameters:**
- `plan-id` (uint): ID of the plan
- `name` (string-ascii 50): Updated plan name
- `amount` (uint): Updated amount
- `billing-cycle` (uint): Updated billing cycle
- `grace-period` (uint): Updated grace period
- `max-retries` (uint): Updated max retries
- `active` (bool): Active status

**Returns:** `(ok true)` on success

**Errors:**
- `err-not-found` (u101): Plan not found
- `err-unauthorized` (u102): Caller is not the merchant
- `err-invalid-params` (u104): Invalid parameters

---

### Read-Only Functions

#### get-plan
Retrieve subscription plan details.

**Parameters:**
- `plan-id` (uint): Plan ID

**Returns:** Plan details or `none`

---

#### get-subscription
Retrieve subscription details.

**Parameters:**
- `subscription-id` (uint): Subscription ID

**Returns:** Subscription details or `none`

---

#### get-payment
Retrieve payment history entry.

**Parameters:**
- `subscription-id` (uint): Subscription ID
- `payment-index` (uint): Payment index

**Returns:** Payment details or `none`

---

#### get-dunning-status
Retrieve dunning status for a subscription.

**Parameters:**
- `subscription-id` (uint): Subscription ID

**Returns:** Dunning status details or `none`

---

#### is-payment-due
Check if a payment is due for a subscription.

**Parameters:**
- `subscription-id` (uint): Subscription ID

**Returns:** `(ok true)` if payment is due, `(ok false)` otherwise

---

#### get-payment-count
Get total number of payment attempts for a subscription.

**Parameters:**
- `subscription-id` (uint): Subscription ID

**Returns:** `(ok count)` - Total payment count

---

#### get-subscription-nonce
Get the current subscription nonce (next subscription ID).

**Returns:** `(ok nonce)` - Current nonce value

---

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | err-owner-only | Action restricted to contract owner |
| u101 | err-not-found | Resource not found |
| u102 | err-unauthorized | Caller not authorized |
| u103 | err-already-exists | Resource already exists |
| u104 | err-invalid-params | Invalid parameters provided |
| u105 | err-subscription-inactive | Subscription is not active |
| u106 | err-payment-failed | Payment transaction failed |
| u107 | err-insufficient-balance | Insufficient balance for payment |
| u108 | err-grace-period-active | Grace period condition error |
| u109 | err-subscription-cancelled | Subscription already cancelled |

## Deployment Guide

### Local Deployment (Devnet)

1. Start a local Clarinet console:
```bash
clarinet console
```

2. Deploy the contract:
```clarity
::deploy .RecurBill
```

### Testnet Deployment

1. Configure your testnet settings in `settings/Testnet.toml`

2. Deploy to testnet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. **Review and Audit**: Ensure the contract has been thoroughly tested and audited

2. Configure mainnet settings in `settings/Mainnet.toml`

3. Deploy to mainnet:
```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

4. **Verify Deployment**: Confirm the contract is deployed correctly using a Stacks explorer

## Security Considerations

### Access Control
- Only plan merchants can update their subscription plans
- Only subscribers can cancel their own subscriptions
- Payment processing is permissionless but strictly validated

### Payment Safety
- All STX transfers are handled through Clarity's built-in `stx-transfer?` function
- Failed payments trigger dunning process rather than immediate suspension
- Grace periods provide buffer time for temporary payment issues

### State Management
- Subscription states are strictly enforced (active, suspended, cancelled)
- Dunning system prevents infinite retry attempts (configurable maximum)
- Payment history provides complete audit trail

### Best Practices for Users

**Merchants:**
- Set reasonable grace periods to accommodate temporary payment failures
- Configure appropriate max retry attempts (3-5 recommended)
- Test subscription plans on testnet before mainnet deployment
- Monitor subscription health and dunning status regularly

**Subscribers:**
- Ensure sufficient STX balance before payment due dates
- Monitor subscription status and payment history
- Cancel subscriptions promptly if no longer needed
- Keep track of next payment dates

### Known Limitations
- Payments must be processed manually by calling `process-payment` - not fully automated
- No automatic notification system for upcoming payments or failures
- Price updates to plans do not affect existing subscriptions
- No partial payment or payment plan options
- Maximum retry limit is hardcoded at 10 attempts

### Recommendations
- Implement off-chain monitoring for payment due dates
- Consider integrating with notification services for payment reminders
- Build frontend interfaces for easier subscription management
- Implement analytics dashboards for merchants
- Consider adding upgrade/downgrade functionality for plan changes

## Development

### Project Structure
```
RecurBill/
├── README.md
└── RecurBill_contract/
    ├── Clarinet.toml
    ├── contracts/
    │   └── RecurBill.clar
    ├── settings/
    │   ├── Devnet.toml
    │   ├── Testnet.toml
    │   └── Mainnet.toml
    └── package.json
```

### Testing

Create comprehensive tests in the `tests/` directory:

```bash
# Run all tests
clarinet test

# Check contract syntax
clarinet check
```

### Contributing

Contributions are welcome. Please ensure:
- All tests pass
- Code follows Clarity best practices
- Documentation is updated for new features
- Security implications are considered

## License

Please refer to the LICENSE file in the repository for licensing information.

## Support

For issues, questions, or contributions, please refer to the project repository.

---

**Disclaimer**: This smart contract handles financial transactions. Users should conduct their own security audits and use at their own risk. Always test thoroughly on testnet before mainnet deployment.
