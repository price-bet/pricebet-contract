// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../test/integration/PricePredictionIntegrationTest.t.sol";
import "../test/integration/FullRoundIntegrationTest.t.sol";

/**
 * @title RunIntegrationTests
 * @notice Script to run integration tests on deployed contracts
 * @dev Executes various integration test scenarios
 */
contract RunIntegrationTests is Script {
    function run() external {
        console.log("Starting integration tests on deployed contracts...");

        // Run basic integration tests
        console.log("\n=== Running Basic Integration Tests ===");
        PricePredictionIntegrationTest basicTest = new PricePredictionIntegrationTest();
        basicTest.setUp();

        try basicTest.testDeployedContractsState() {
            console.log("Deployed contracts state test passed");
        } catch {
            console.log("Deployed contracts state test failed");
        }

        try basicTest.testPlaceBetsIntegration() {
            console.log("Place bets integration test passed");
        } catch {
            console.log("Place bets integration test failed");
        }

        // Run full round tests
        console.log("\n=== Running Full Round Tests ===");
        FullRoundIntegrationTest fullTest = new FullRoundIntegrationTest();
        fullTest.setUp();

        try fullTest.testCompleteRoundFlow() {
            console.log("Complete round flow test passed");
        } catch {
            console.log("Complete round flow test failed");
        }

        console.log("\n=== Integration Tests Completed ===");
    }
}
