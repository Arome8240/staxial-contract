# Staxial Health System - Deployment Guide

## Prerequisites

1. Install Clarinet CLI:
```bash
curl -L https://github.com/hirosystems/clarinet/releases/download/v2.0.0/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin/
```

2. Create a Stacks wallet and fund it with STX tokens
   - Testnet: Use the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet)
   - Mainnet: Purchase STX from an exchange

3. Set up your deployment wallet:
```bash
# Generate a new wallet or import existing one
clarinet integrate
```

## Contract Overview

The Staxial Health System consists of 5 smart contracts:

1. **health-token** - SIP-010 fungible token for platform transactions
2. **hospital-registry** - Hospital registration and verification system
3. **patient-records** - Patient medical records with access control
4. **appointments** - Appointment booking and payment system
5. **prescriptions** - Prescription issuance and pharmacy fulfillment

## Deployment Order

Contracts must be deployed in this specific order due to dependencies:

1. health-token (no dependencies)
2. hospital-registry (depends on health-token)
3. patient-records (depends on hospital-registry)
4. appointments (depends on hospital-registry, health-token)
5. prescriptions (depends on hospital-registry)

## Testnet Deployment

### Step 1: Check Contract Syntax

```bash
clarinet check
```

### Step 2: Run Tests

```bash
clarinet test
```

### Step 3: Deploy to Testnet

```bash
# Deploy using the deployment plan
clarinet deployments apply -p deployments/testnet-plan.yaml

# Or deploy manually one by one
clarinet deployments generate --testnet
```

### Step 4: Verify Deployment

After deployment, verify contracts on [Stacks Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet)

Update the contract addresses in your `.env` file:

```env
NEXT_PUBLIC_HEALTH_TOKEN_ADDRESS=ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.health-token
NEXT_PUBLIC_HOSPITAL_REGISTRY_ADDRESS=ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.hospital-registry
NEXT_PUBLIC_PATIENT_RECORDS_ADDRESS=ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.patient-records
NEXT_PUBLIC_APPOINTMENTS_ADDRESS=ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.appointments
NEXT_PUBLIC_PRESCRIPTIONS_ADDRESS=ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.prescriptions
```

## Mainnet Deployment

### Pre-Deployment Checklist

- [ ] All contracts have been thoroughly tested on testnet
- [ ] Security audit has been completed
- [ ] All contract functions have been verified
- [ ] Deployment wallet has sufficient STX for gas fees (~1 STX per contract)
- [ ] Emergency procedures are documented
- [ ] Monitoring and alerting are set up

### Step 1: Final Security Review

```bash
# Run all tests
clarinet test

# Check for any warnings
clarinet check
```

### Step 2: Deploy to Mainnet

```bash
# Deploy using the mainnet deployment plan
clarinet deployments apply -p deployments/mainnet-plan.yaml --mainnet
```

### Step 3: Verify on Mainnet

Verify all contracts on [Stacks Explorer (Mainnet)](https://explorer.hiro.so/?chain=mainnet)

### Step 4: Update Production Environment

Update production `.env` with mainnet contract addresses:

```env
NEXT_PUBLIC_NETWORK=mainnet
NEXT_PUBLIC_HEALTH_TOKEN_ADDRESS=SP[YOUR_ADDRESS].health-token
NEXT_PUBLIC_HOSPITAL_REGISTRY_ADDRESS=SP[YOUR_ADDRESS].hospital-registry
NEXT_PUBLIC_PATIENT_RECORDS_ADDRESS=SP[YOUR_ADDRESS].patient-records
NEXT_PUBLIC_APPOINTMENTS_ADDRESS=SP[YOUR_ADDRESS].appointments
NEXT_PUBLIC_PRESCRIPTIONS_ADDRESS=SP[YOUR_ADDRESS].prescriptions
```

## Post-Deployment Tasks

### 1. Initialize Contracts

After deployment, initialize the contracts with required data:

```clarity
;; Example: Set platform fee in appointments contract
(contract-call? .appointments set-platform-fee u250) ;; 2.5%
```

### 2. Verify Hospital Registry

Ensure the hospital registry is properly configured:

```clarity
;; Check minimum stake requirement
(contract-call? .hospital-registry get-min-stake)
```

### 3. Set Up Monitoring

Monitor contract events and transactions:
- Set up alerts for failed transactions
- Monitor token transfers
- Track hospital registrations
- Monitor appointment bookings

### 4. Document Contract Addresses

Create a `CONTRACT_ADDRESSES.md` file with all deployed contract addresses for reference.

## Troubleshooting

### Common Issues

1. **Insufficient STX for deployment**
   - Ensure your wallet has at least 1 STX per contract
   - Check current network fees

2. **Contract dependency errors**
   - Verify contracts are deployed in the correct order
   - Check that contract references use correct addresses

3. **Transaction timeout**
   - Increase gas limit in deployment plan
   - Wait for network congestion to clear

### Getting Help

- [Stacks Discord](https://discord.gg/stacks)
- [Clarinet Documentation](https://docs.hiro.so/clarinet)
- [Stacks Forum](https://forum.stacks.org)

## Rollback Procedure

If issues are discovered post-deployment:

1. Do NOT attempt to delete or modify deployed contracts (immutable)
2. Deploy a new version with fixes
3. Update frontend to point to new contract addresses
4. Migrate data if necessary
5. Communicate changes to users

## Security Considerations

- Never commit private keys to version control
- Use hardware wallets for mainnet deployments
- Implement multi-sig for contract ownership
- Set up monitoring for suspicious activity
- Have an incident response plan ready

## Cost Estimates

### Testnet
- Free STX from faucet
- Estimated total: ~0.7 STX for all contracts

### Mainnet
- health-token: ~0.1 STX
- hospital-registry: ~0.15 STX
- patient-records: ~0.15 STX
- appointments: ~0.15 STX
- prescriptions: ~0.15 STX
- **Total: ~0.7 STX** (plus buffer for retries)

## Next Steps

After successful deployment:

1. Update SDK with contract addresses
2. Deploy frontend applications
3. Begin beta testing with select hospitals
4. Monitor system performance
5. Gather user feedback
6. Plan for future upgrades
