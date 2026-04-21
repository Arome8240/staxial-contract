# Staxial Health - Smart Contracts

Decentralized health management system built on the Stacks blockchain using Clarity smart contracts.

## Overview

This repository contains the smart contracts for a multi-hospital health management platform where:
- Hospitals can register and stake tokens
- Patients can manage their medical records
- Appointments can be booked and tracked
- Prescriptions can be issued and verified

## Contracts

### 1. Health Token (SIP-010 Fungible Token)
- Platform utility token
- Staking mechanism for hospital registration
- Reward distribution system
- Role-based access control

### 2. Hospital Registry
- Hospital registration with token stake
- Hospital verification by admin
- Status management (pending, active, suspended, revoked)
- Rating and reputation system

### 3. Patient Records
- Patient registration
- Medical record management with IPFS references
- Access control and consent management
- Audit trail for record access

### 4. Appointments
- Appointment booking with hospitals
- Payment in platform tokens
- Doctor management and assignment
- Status tracking (pending, confirmed, completed, cancelled)
- Cancellation with refunds
- Dispute resolution system
- Platform fee management

### 5. Prescriptions
- Prescription issuance by verified hospitals
- Multiple medications per prescription
- Pharmacy registry and verification
- Prescription fulfillment tracking
- Expiry management
- Patient prescription history

## Development

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity development tool

### Setup
```bash
# Install Clarinet
curl -L https://github.com/hirosystems/clarinet/releases/download/v1.7.0/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin/

# Check contracts
clarinet check

# Run tests
clarinet test

# Start console
clarinet console
```

### Testing
```bash
# Run all tests
clarinet test

# Run specific test file
clarinet test tests/health-token_test.ts
```

### Deployment

See [DEPLOYMENT.md](./DEPLOYMENT.md) for detailed deployment instructions.

#### Quick Start - Testnet
```bash
clarinet deployments apply -p deployments/testnet-plan.yaml
```

#### Quick Start - Mainnet
```bash
clarinet deployments apply -p deployments/mainnet-plan.yaml --mainnet
```

## Architecture

```
┌─────────────────┐
│  Health Token   │ (SIP-010 Fungible Token)
└────────┬────────┘
         │
         ├─────────────────┐
         │                 │
┌────────▼────────┐  ┌────▼──────────────┐
│ Hospital        │  │ Patient Records   │
│ Registry        │  │                   │
└────────┬────────┘  └───────────────────┘
         │
         ├─────────────────┐
         │                 │
┌────────▼────────┐  ┌────▼──────────────┐
│ Appointments    │  │ Prescriptions     │
│                 │  │                   │
└─────────────────┘  └───────────────────┘
```

## Security

- All contracts use Clarity 2.0 for enhanced security
- Role-based access control
- Reentrancy protection through Clarity's design
- Comprehensive test coverage

## License

MIT
