# Bug Bounty Payout Automation Smart Contract

## Overview

This smart contract automates the process of bug bounty submissions, validation, and payouts on the Stacks blockchain. It provides a decentralized platform for security researchers to submit bug reports and receive automated compensation based on severity levels and community validation.

## Features

- **Automated Bug Report Submission**: Security researchers can submit detailed bug reports with severity classifications
- **Validator Network**: Registered validators stake STX tokens to participate in the validation process
- **Consensus-Based Approval**: Bug reports are approved through a voting mechanism requiring 60% consensus
- **Tiered Payout System**: Different severity levels receive different payout amounts
- **Reputation System**: Both reporters and validators build reputation scores based on their participation
- **Treasury Management**: Contract maintains a treasury for automated payouts
- **Administrative Controls**: Owner can pause/unpause contract and adjust parameters

## Contract Architecture

### Data Structures

#### Bug Reports
- Reporter address
- Title and description (limited to 100 and 500 characters respectively)
- Severity level (1-5)
- Status tracking (submitted, under-review, approved, rejected, paid)
- Voting statistics
- Payout information

#### Validators
- Stake amount (minimum 1 STX)
- Reputation score
- Validation history
- Active status

#### Reporters
- Total and valid report counts
- Reputation score
- Total earnings

### Severity Levels and Payouts

| Severity | Description | Payout (STX) |
|----------|-------------|--------------|
| 1 | Critical | 100 |
| 2 | High | 50 |
| 3 | Medium | 25 |
| 4 | Low | 10 |
| 5 | Informational | 5 |

## Core Functions

### Public Functions

#### Contract Management
- `initialize-contract()`: Initialize severity payouts (owner only)
- `fund-treasury(amount)`: Add funds to the contract treasury
- `pause-contract()`: Pause contract operations (owner only)
- `unpause-contract()`: Resume contract operations (owner only)

#### Validator Operations
- `register-validator(stake-amount)`: Register as a validator with minimum stake
- `vote-on-report(report-id, vote)`: Vote on bug reports (1=approve, 2=reject)

#### Reporter Operations
- `submit-bug-report(title, description, severity)`: Submit a new bug report

#### Administrative Functions
- `update-severity-payout(severity, amount)`: Modify payout amounts (owner only)
- `update-voting-period(blocks)`: Adjust voting period duration (owner only)
- `emergency-withdraw(amount)`: Emergency fund withdrawal (owner only)

### Read-Only Functions

- `get-bug-report(report-id)`: Retrieve bug report details
- `get-validator-info(validator)`: Get validator information
- `get-reporter-reputation(reporter)`: Get reporter reputation data
- `get-severity-payout(severity)`: Get payout amount for severity level
- `get-contract-stats()`: Get overall contract statistics
- `get-vote(report-id, validator)`: Get specific vote information

## Workflow

### 1. Setup Phase
1. Deploy contract
2. Call `initialize-contract()` to set up severity payouts
3. Fund treasury using `fund-treasury()`
4. Validators register using `register-validator()`

### 2. Bug Reporting Process
1. Security researcher submits bug report using `submit-bug-report()`
2. Report enters "submitted" status
3. Validators have 24 hours (144 blocks) to vote
4. Minimum 3 votes required for consensus
5. 60% approval rate needed for payout

### 3. Validation Process
1. Registered validators review submitted reports
2. Cast votes (approve/reject) using `vote-on-report()`
3. System automatically checks for consensus after each vote
4. Reports approved with 60%+ consensus trigger automatic payout
5. Reports with <40% approval are automatically rejected

### 4. Payout Process
1. Approved reports trigger automatic STX transfer to reporter
2. Treasury balance is updated
3. Reporter reputation is increased
4. Validators who voted correctly receive reputation rewards

## Error Codes

| Code | Description |
|------|-------------|
| 100 | Unauthorized access |
| 101 | Invalid severity level |
| 102 | Insufficient contract funds |
| 103 | Bug report not found |
| 104 | Report already paid |
| 105 | Report already exists |
| 106 | Invalid report status |
| 107 | Voting period expired |
| 108 | Already voted on this report |
| 109 | Invalid vote value |
| 110 | Minimum stake requirement not met |
| 111 | Invalid amount |
| 112 | Invalid input parameters |

## Configuration Parameters

- **Minimum Validator Stake**: 1 STX (1,000,000 microSTX)
- **Voting Period**: 144 blocks (approximately 24 hours)
- **Consensus Threshold**: 60%
- **Minimum Votes for Decision**: 3
- **Auto-reject Threshold**: <40% approval

## Security Considerations

### Access Controls
- Contract owner has administrative privileges
- Only registered validators can vote
- Stake requirements prevent spam attacks

### Validation Safeguards
- Time-limited voting periods
- Minimum vote requirements
- Consensus thresholds prevent single-point manipulation
- Emergency pause functionality

### Economic Security
- Validator staking aligns incentives
- Reputation system encourages quality participation
- Treasury management prevents overpayment