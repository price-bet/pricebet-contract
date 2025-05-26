# ============================================================================
# Integration Test Commands
# ============================================================================

# Default test environment variables
RPC_URL ?= test
VERBOSITY ?= -vvvv

# Run tests on local Anvil environment
test-local:
	@echo "=== Running Integration Tests on Local Environment ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --rpc-url http://localhost:8545 --broadcast --unlocked $(VERBOSITY)

# Run tests without broadcasting transactions (dry run)
test-dry:
	@echo "=== Running Integration Tests (No Transaction Broadcasting) ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --rpc-url $(RPC_URL) $(VERBOSITY)

getCurrentRoundInfo:
	@echo "=== Getting Current Round Information ==="
	$(eval POOL_ADDRESS=$(shell jq -r '.pricePrediction.pool' script/deployments/deployedContracts.json))
	cast call $(POOL_ADDRESS) "currentInitialPoolAmount()" --rpc-url $(RPC_URL)

	cast call $(POOL_ADDRESS) "getCurrentRoundInfo()(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,bool,bool)" --rpc-url $(RPC_URL)


# Help command
help:
	@echo "Available test commands:"
	@echo "  make test        - Run all integration tests"
	@echo "  make test-local  - Run tests on local Anvil environment"
	@echo "  make test-dry    - Run tests without broadcasting transactions"
	@echo ""
	@echo "Optional parameters:"
	@echo "  RPC_URL=<url>    - Set RPC URL (default: test)"
	@echo "  VERBOSITY=-v|-vv|-vvv|-vvvv  - Set verbosity level (default: -vvvv)"
