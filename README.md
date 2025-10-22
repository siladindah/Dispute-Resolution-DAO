# ⚖️ Dispute Resolution DAO

A decentralized autonomous organization for resolving disputes through community voting and professional arbitration on the Stacks blockchain.

## 🎯 Overview

The Dispute Resolution DAO provides a transparent, trustless system for resolving conflicts between parties. Users can create disputes, stake tokens, vote on outcomes, or serve as arbitrators to earn rewards.

## ✨ Features

- 🏛️ **Community Voting**: Stakeholders vote on dispute outcomes
- 👨‍⚖️ **Professional Arbitration**: Certified arbitrators for complex cases  
- 💰 **Economic Incentives**: Stake tokens and earn rewards for correct decisions
- 🔒 **Trustless Escrow**: Automatic fund distribution based on outcomes
- 📝 **Evidence Submission**: Parties can submit evidence to support their case
- 🚨 **Challenge System**: Appeal arbitrator decisions through community vote

## 🚀 Quick Start

### Prerequisites
- [Clarinet](https://docs.hiro.so/stacks/clarinet) installed
- STX tokens for staking and dispute creation

### Installation
```bash
git clone <repository-url>
cd Dispute-Resolution-DAO
clarinet check
```

## 📋 Usage Instructions

### 1. Stake Tokens 💎
```clarity
(contract-call? .dispute-resolution-dao stake-tokens u1000000)
```

### 2. Create a Dispute ⚡
```clarity
(contract-call? .dispute-resolution-dao create-dispute 
  'SP1ABCD...DEFENDANT 
  u500000 
  "Payment not received for services")
```

### 3. Submit Evidence 📄
```clarity
(contract-call? .dispute-resolution-dao submit-evidence 
  u1 
  "Screenshots and communication logs attached")
```

### 4. Vote on Disputes 🗳️
```clarity
(contract-call? .dispute-resolution-dao vote-on-dispute 
  u1 
  true 
  u100000)
```

### 5. Become an Arbitrator 👩‍⚖️
```clarity
(contract-call? .dispute-resolution-dao register-arbitrator)
```

### 6. Arbitrate Disputes ⚖️
```clarity
(contract-call? .dispute-resolution-dao assign-arbitrator u1)
(contract-call? .dispute-resolution-dao arbitrate-dispute 
  u1 
  "Based on evidence, plaintiff claim is valid" 
  true)
```

## 📊 Contract Functions

### Core Functions
- `stake-tokens` - Stake STX to participate in governance
- `unstake-tokens` - Withdraw staked tokens
- `create-dispute` - Create new dispute (requires minimum stake)
- `fund-dispute` - Defendant funds the disputed amount
- `submit-evidence` - Submit supporting evidence

### Voting & Resolution
- `vote-on-dispute` - Community voting with stake-weighted power
- `resolve-dispute-by-voting` - Finalize disputes through voting
- `escalate-to-arbitration` - Move to professional arbitration
- `assign-arbitrator` - Arbitrator takes on a case
- `arbitrate-dispute` - Professional arbitrator resolves dispute

### Governance
- `register-arbitrator` - Become a certified arbitrator
- `challenge-arbitrator-decision` - Appeal through community vote
- `claim-voting-rewards` - Collect rewards for correct votes
- `withdraw-from-resolved-dispute` - Claim winnings from resolved cases

### Read-Only Functions
- `get-dispute` - View dispute details
- `get-user-stake` - Check user's staked amount
- `get-arbitrator-info` - View arbitrator statistics
- `get-dao-stats` - Overall DAO metrics
- `can-vote-on-dispute` - Check voting eligibility

## 💡 How It Works

### Dispute Lifecycle
1. **Creation** 🆕 - Plaintiff creates dispute with minimum stake
2. **Funding** 💰 - Defendant funds disputed amount  
3. **Evidence** 📋 - Both parties submit supporting evidence
4. **Voting** 🗳️ - Community votes with stake-weighted power (144 blocks)
5. **Resolution** ✅ - Automatic resolution or escalation to arbitration
6. **Rewards** 🎉 - Winners and correct voters receive rewards

### Economic Model
- **Minimum Stake**: 1,000,000 µSTX to create disputes
- **Arbitrator Stake**: 5,000,000 µSTX to become arbitrator
- **Voting Period**: 144 blocks (~24 hours)
- **Rewards**: Winners receive 2x stake, losers receive 0.5x stake
- **Voting Rewards**: Correct voters receive 110% of stake back

### Arbitrator System
- Maximum 20 arbitrators at any time
- Reputation system based on successful resolutions
- Active dispute limits to prevent overload
- Economic incentives aligned with fair decisions

## 🔧 Constants

- `VOTING_PERIOD`: 144 blocks
- `MIN_STAKE`: 1,000,000 µSTX  
- `ARBITRATOR_STAKE`: 5,000,000 µSTX
- `MAX_ARBITRATORS`: 20

## 🛡️ Security Features

- Stake requirements prevent spam disputes
- Time-locked voting periods ensure fair participation
- Economic incentives discourage frivolous claims
- Multi-layer resolution (voting + arbitration)
- Challenge system for accountability

## 🧪 Testing

```bash
npm install
npm test
```

## 📜 License

MIT License - see LICENSE file for details.


---

Built with ❤️ on Stacks blockchain
