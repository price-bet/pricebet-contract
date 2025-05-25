# Integration test execution targets
.PHONY: test-integration-basic test-integration-full test-integration-suite test-integration-all
.PHONY: test-full-round test-full-round-debug test-full-round-gas test-full-round-automation
.PHONY: test-price-prediction test-price-prediction-debug test-price-prediction-gas
.PHONY: test-betting-functions test-oracle-functions test-admin-functions test-monitoring-functions
.PHONY: test-integration-ordered test-integration-parallel test-integration-report

# ============================================================================
# Price Prediction Integration Tests
# ============================================================================

# Run all price prediction tests
test-price-prediction:
	@echo "=== Running Price Prediction Integration Tests ==="
	forge test --match-contract "PricePredictionIntegrationTest" --rpc-url test -vv

# Run with detailed debugging
test-price-prediction-debug:
	@echo "=== Running Price Prediction Tests (Debug Mode) ==="
	forge test --match-contract "PricePredictionIntegrationTest" --rpc-url test -vvvv

# Run with gas reporting
test-price-prediction-gas:
	@echo "=== Running Price Prediction Tests (Gas Report) ==="
	forge test --match-contract "PricePredictionIntegrationTest" --rpc-url test --gas-report -vv

# ============================================================================
# Full Round Integration Tests
# ============================================================================

# Run all full round tests
test-full-round:
	@echo "=== Running Full Round Integration Tests ==="
	forge test --match-contract "FullRoundIntegrationTest" --rpc-url test -vv

# Run with detailed debugging
test-full-round-debug:
	@echo "=== Running Full Round Tests (Debug Mode) ==="
	forge test --match-contract "FullRoundIntegrationTest" --rpc-url test -vvvv

# Run with gas reporting
test-full-round-gas:
	@echo "=== Running Full Round Tests (Gas Report) ==="
	forge test --match-contract "FullRoundIntegrationTest" --rpc-url test --gas-report -vv

# Test complete round flow specifically
test-complete-round-flow:
	@echo "=== Testing Complete Round Flow ==="
	forge test --match-test "testCompleteRoundFlow" --rpc-url test -vvv

# Test automation flow specifically
test-full-round-automation:
	@echo "=== Testing Automation Flow ==="
	forge test --match-test "testAutomationFlow" --rpc-url test -vvv

# ============================================================================
# Combined Integration Tests
# ============================================================================

# Run basic integration tests first
test-integration-basic: test-price-prediction
	@echo "Basic integration tests completed"

# Run full round tests
test-integration-full: test-full-round
	@echo "Full round integration tests completed"

# Run complete test suite
test-integration-suite:
	@echo "=== Running Complete Integration Test Suite ==="
	forge test --match-contract "IntegrationTestSuite" --rpc-url test -vvv
	@echo "Integration test suite completed"

# Run all integration tests in sequence
test-integration-all: test-integration-basic test-integration-full test-integration-suite
	@echo "=== All Integration Tests Completed ==="

# Run tests in logical order
test-integration-ordered:
	@echo "=== Running Integration Tests in Logical Order ==="
	@echo "Phase 1: Contract State Verification"
	forge test --match-test "testDeployedContractsState" --rpc-url test -vv
	@echo "Phase 2: Oracle Integration"
	forge test --match-test "testOraclePriceRetrieval" --rpc-url test -vv
	@echo "Phase 3: Basic Betting"
	forge test --match-test "testPlaceBetsIntegration" --rpc-url test -vv
	forge test --match-test "testMultipleBetsWithReferrer" --rpc-url test -vv
	@echo "Phase 4: Complete Round Flow"
	forge test --match-test "testCompleteRoundFlow" --rpc-url test -vv
	@echo "Phase 5: Automation Flow"
	forge test --match-test "testAutomationFlow" --rpc-url test -vv
	@echo "All tests completed in order"

# Run tests in parallel (faster but less organized output)
test-integration-parallel:
	@echo "=== Running Integration Tests in Parallel ==="
	forge test --match-path "test/integration/*" --rpc-url test -vv

# ============================================================================
# Specific Test Categories
# ============================================================================

# Run betting-related tests
test-betting-functions:
	@echo "=== Testing Betting Functions ==="
	forge test --match-test "testPlaceBetsIntegration" --rpc-url test -vvv
	forge test --match-test "testMultipleBetsWithReferrer" --rpc-url test -vvv
	forge test --match-test "testCompleteRoundFlow" --rpc-url test -vvv

# Run oracle-related tests
test-oracle-functions:
	@echo "=== Testing Oracle Functions ==="
	forge test --match-test "testOraclePriceRetrieval" --rpc-url test -vvv

# Run admin-related tests
test-admin-functions:
	@echo "=== Testing Admin Functions ==="
	forge test --match-test "testAdminFunctions" --rpc-url test -vvv

# Run monitoring-related tests
test-monitoring-functions:
	@echo "=== Testing Monitoring Functions ==="
	forge test --match-test "testRoundProgression" --rpc-url test -vvv
	forge test --match-test "testContractRunDays" --rpc-url test -vvv
	forge test --match-test "testUserRewards" --rpc-url test -vvv

# Run automation-related tests
test-automation-functions:
	@echo "=== Testing Automation Functions ==="
	forge test --match-test "testAutomationFlow" --rpc-url test -vvv

# ============================================================================
# Reporting and Analysis
# ============================================================================

# Run with detailed gas reporting
test-integration-gas:
	@echo "=== Running Integration Tests with Gas Report ==="
	forge test --match-path "test/integration/*" --rpc-url test --gas-report -vv

# Generate comprehensive test report
test-integration-report:
	@echo "=== Generating Integration Test Report ==="
	@mkdir -p reports
	forge test --match-path "test/integration/*" --rpc-url test --json > reports/integration-test-results.json
	forge test --match-path "test/integration/*" --rpc-url test --gas-report > reports/gas-usage-report.txt
	@echo "Reports generated in ./reports/"

# Run tests with coverage
test-integration-coverage:
	@echo "=== Running Integration Tests with Coverage ==="
	forge coverage --match-path "test/integration/*" --report lcov --report-file reports/coverage.lcov

# ============================================================================
# Debug and Troubleshooting
# ============================================================================

# Debug specific test failures
test-debug-basic:
	forge test --match-contract "PricePredictionIntegrationTest" --rpc-url test -vvvv

test-debug-full:
	forge test --match-contract "FullRoundIntegrationTest" --rpc-url test -vvvv

# Test specific phases
test-phase-1: test-monitoring-functions
	@echo "Phase 1 (Monitoring) completed"

test-phase-2: test-betting-functions
	@echo "Phase 2 (Betting) completed"

test-phase-3: test-automation-functions
	@echo "Phase 3 (Automation) completed"

# Quick health check
test-health-check:
	@echo "=== Running Health Check ==="
	forge test --match-test "testDeployedContractsState" --rpc-url test -v
	forge test --match-test "testRoundProgression" --rpc-url test -v

# ============================================================================
# Utility Targets
# ============================================================================

# Clean test artifacts
clean-test:
	@echo "Cleaning test artifacts..."
	rm -rf reports/
	rm -rf cache/
	rm -rf out/

# Setup test environment
setup-test:
	@echo "Setting up test environment..."
	@mkdir -p reports
	forge build

# Show test help
test-help:
	@echo "Available test targets:"
	@echo "  test-price-prediction      - Run price prediction tests"
	@echo "  test-full-round           - Run full round tests"
	@echo "  test-integration-all      - Run all integration tests"
	@echo "  test-integration-ordered  - Run tests in logical order"
	@echo "  test-betting-functions    - Run betting-related tests"
	@echo "  test-automation-functions - Run automation tests"
	@echo "  test-integration-gas      - Run with gas reporting"
	@echo "  test-integration-report   - Generate comprehensive report"
	@echo "  test-health-check         - Quick system health check"
	@echo "  test-help                 - Show this help"

# Default target
.DEFAULT_GOAL := test-help
