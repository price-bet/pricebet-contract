# ============================================================================
# Integration Test Commands
# ============================================================================

# Default test environment variables
RPC_URL ?= test
VERBOSITY ?= -vvvv

# Run all integration tests
test:
	@echo "=== Running Integration Tests ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --rpc-url $(RPC_URL) --broadcast $(VERBOSITY)

# Run tests on local Anvil environment
test-local:
	@echo "=== Running Integration Tests on Local Environment ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --rpc-url http://localhost:8545 --broadcast $(VERBOSITY)

# Run tests without broadcasting transactions (dry run)
test-dry:
	@echo "=== Running Integration Tests (No Transaction Broadcasting) ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --rpc-url $(RPC_URL) $(VERBOSITY)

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
