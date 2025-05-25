# ============================================================================
# Integration Test Script Commands
# ============================================================================

# Run all integration tests
run-all-integration-tests:
	@echo "=== Running All Integration Tests ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --rpc-url test --broadcast -vvvv

# Run only basic tests
run-basic-tests:
	@echo "=== Running Basic Integration Tests ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "runBasicTests()" --rpc-url test --broadcast -vvvv

# Run only full round tests
run-full-round-tests:
	@echo "=== Running Full Round Tests ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "runFullRoundTests()" --rpc-url test --broadcast -vvvv

# Individual test functions
test-deployed-contracts:
	@echo "=== Testing Deployed Contracts State ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testDeployedContractsOnly()" --rpc-url test -vvvv

test-place-bets:
	@echo "=== Testing Place Bets ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testPlaceBetsOnly()" --rpc-url test --broadcast -vvvv

test-multiple-bets:
	@echo "=== Testing Multiple Bets ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testMultipleBetsOnly()" --rpc-url test --broadcast -vvvv

test-oracle-price:
	@echo "=== Testing Oracle Price ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testOraclePriceOnly()" --rpc-url test -vvvv

test-complete-round-flow:
	@echo "=== Testing Complete Round Flow ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testCompleteRoundFlowOnly()" --rpc-url test --broadcast -vvvv

test-admin-functions:
	@echo "=== Testing Admin Functions ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testAdminFunctionsOnly()" --rpc-url test --broadcast -vvvv

test-user-rewards:
	@echo "=== Testing User Rewards ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testUserRewardsOnly()" --rpc-url test -vvvv

# Dry run versions (no broadcasting)
test-place-bets-dry:
	@echo "=== Testing Place Bets (Dry Run) ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testPlaceBetsOnly()" --rpc-url test -vvvv

test-multiple-bets-dry:
	@echo "=== Testing Multiple Bets (Dry Run) ==="
	forge script script/RunIntegrationTests.s.sol:RunIntegrationTests --sig "testMultipleBetsOnly()" --rpc-url test -vvvv

# Help command
integration-test-help:
	@echo "Available integration test commands:"
	@echo "  make run-all-integration-tests  - Run all tests"
	@echo "  make run-basic-tests           - Run basic tests only"
	@echo "  make run-full-round-tests      - Run full round tests only"
	@echo "  make test-deployed-contracts   - Test contract deployment state"
	@echo "  make test-place-bets           - Test place bets functionality"
	@echo "  make test-multiple-bets        - Test multiple bets with referrer"
	@echo "  make test-oracle-price         - Test oracle price retrieval"
	@echo "  make test-complete-round-flow  - Test complete round flow"
	@echo "  make test-admin-functions      - Test admin functions"
	@echo "  make test-user-rewards         - Test user rewards calculation"
	@echo "  make test-*-dry               - Run tests without broadcasting"
