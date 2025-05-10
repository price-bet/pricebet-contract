# PriceBet Contract

Smart contract implementation for the Bitcoin Price Prediction Pool platform.

## Overview

PriceBet is a decentralized application where users can participate in Bitcoin price prediction games. Players predict the future BTC price, and those closest to the actual price win rewards from the pool. The platform features a referral system, multiple winner support, and transparent round management.

The contract implements a round-based prediction system with clearly defined phases:
- Betting phase: Users place bets with their price predictions
- Locked phase: No more bets accepted, waiting for result
- Result phase: Actual BTC price is submitted and winners determined
- Settlement phase: Winners can claim their rewards

Key features include:
- USDT-based betting system
- Referral rewards for bringing new players
- Equal reward distribution among winners
- Admin controls for pool management
- Emergency pause functionality
- Final round mode for contract end-of-life

## Installation

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- [Git](https://git-scm.com/downloads)

### Setup

1. Clone the repository with submodules:

```bash
git clone --recursive https://github.com/price-bet/pricebet-contract.git
cd pricebet-contract
```

If you've already cloned the repository without submodules:

```bash
git submodule update --init --recursive
```

2. Install dependencies:

```bash
forge install
```

3. Build the project:

```bash
forge build
```

4. Run tests:

```bash
forge test
```

## Usage

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

### Format

```shell
$ forge fmt
```

### Deploy

```shell
$ forge script script/3_DeployBoth.s.sol:DeployBothScript --fork-url http://localhost:8545 --broadcast --verify false
$ forge script script/3_DeployBoth.s.sol:DeployBothScript --rpc-url http://localhost:8545 --broadcast --skip-simulation

# Local testnet
NETWORK=test forge script script/3_DeployBoth.s.sol:DeployBothScript --rpc-url test --broadcast --verify false

# Sepolia
NETWORK=sepolia forge script script/3_DeployBoth.s.sol:DeployBothScript --rpc-url sepolia --broadcast

# BSC Testnet
NETWORK=bsc forge script script/3_DeployBoth.s.sol:DeployBothScript --rpc-url bsc --broadcast


```

## License

MIT
