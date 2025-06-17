// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "forge-std/console.sol";

/**
 * @title VerifyContractsScript
 * @notice Reads deployedContracts.json and verifies selected contracts based on bool flags
 * @dev Modify the bool flags below to control which contracts to verify
 * @dev Requires BSC_API_KEY environment variable for BSC network
 */
contract VerifyContractsScript is Script {
    // ========================================
    // VERIFICATION CONTROL FLAGS
    // ========================================
    // Modify these flags to control which contracts to verify
    bool constant VERIFY_PREDICTION_VAULT = false; // Prediction Vault verification
    bool constant VERIFY_PREDICTION_POOL = false; // Prediction Pool verification (DEFAULT: ON)
    bool constant VERIFY_ODDEVEN_VAULT = false; // OddEven Vault verification
    bool constant VERIFY_ODDEVEN_POOL = true; // OddEven Pool verification (DEFAULT: ON)
    bool constant VERIFY_BTC_PRICE_FEED = false; // BTC Price Feed verification (external contract)
    // ========================================

    struct DeploymentInfo {
        address predictionVault;
        address predictionPool;
        address oddEvenVault;
        address oddEvenPool;
        address usdt;
        address btcPriceFeed;
    }

    DeploymentInfo public deploymentInfo;

    /**
     * @notice Gets the appropriate API key based on the network
     * @return apiKey The API key for the current network
     * @return networkName The name of the network
     */
    function getNetworkApiKey() internal view returns (string memory apiKey, string memory networkName) {
        uint256 chainId = block.chainid;

        if (chainId == 97 || chainId == 56) {
            // BSC Testnet or Mainnet
            apiKey = vm.envOr("BSCSCAN_API_KEY", string(""));
            networkName = chainId == 97 ? "BSC Testnet" : "BSC Mainnet";
        } else if (chainId == 1 || chainId == 11155111) {
            // Ethereum Mainnet or Sepolia
            apiKey = vm.envOr("ETHERSCAN_API_KEY", string(""));
            networkName = chainId == 1 ? "Ethereum Mainnet" : "Sepolia Testnet";
        } else {
            // Unknown network
            apiKey = vm.envOr("ETHERSCAN_API_KEY", vm.envOr("BSC_API_KEY", string("")));
            networkName = "Unknown Network";
        }
    }

    /**
     * @notice Validates API key and provides setup instructions
     * @return isValid True if API key is available and appears valid
     */
    function validateApiKey() internal view returns (bool isValid) {
        (string memory apiKey, string memory networkName) = getNetworkApiKey();

        console.log("===========================================");
        console.log("API KEY VALIDATION");
        console.log("===========================================");
        console.log("Network:", networkName);
        console.log("Chain ID:", block.chainid);

        if (bytes(apiKey).length == 0) {
            console.log("Status: [MISSING]");
            console.log("");
            console.log("ERROR: No API key found!");
            console.log("");
            console.log("Setup Instructions:");
            console.log("1. Get your API key:");

            if (block.chainid == 97 || block.chainid == 56) {
                console.log("   - Visit: https://bscscan.com/apis");
                console.log("   - Register and create a new API key");
                console.log("2. Set environment variable:");
                console.log("   export BSCSCAN_API_KEY=your_api_key_here");
                console.log("   # or add to .env file:");
                console.log("   echo 'BSCSCAN_API_KEY=your_api_key_here' >> .env");
            } else {
                console.log("   - Visit: https://etherscan.io/apis");
                console.log("   - Register and create a new API key");
                console.log("2. Set environment variable:");
                console.log("   export ETHERSCAN_API_KEY=your_api_key_here");
                console.log("   # or add to .env file:");
                console.log("   echo 'ETHERSCAN_API_KEY=your_api_key_here' >> .env");
            }

            console.log("3. Reload environment:");
            console.log("   source .env");
            console.log("4. Run the script again");
            console.log("===========================================");
            return false;
        }

        // Basic API key format validation
        if (bytes(apiKey).length < 10) {
            console.log("Status: [INVALID - TOO SHORT]");
            console.log("API Key Length:", bytes(apiKey).length);
            console.log("Expected: At least 10 characters");
            console.log("Please check your API key format");
            return false;
        }

        console.log("Status: [FOUND]");
        console.log("API Key Length:", bytes(apiKey).length);
        console.log(
            "API Key Preview:",
            string(
                abi.encodePacked(
                    substring(apiKey, 0, 4), "...", substring(apiKey, bytes(apiKey).length - 4, bytes(apiKey).length)
                )
            )
        );
        console.log("===========================================");

        return true;
    }

    /**
     * @notice Helper function to extract substring
     * @param str The source string
     * @param startIndex Starting index
     * @param endIndex Ending index
     * @return result The substring
     */
    function substring(string memory str, uint256 startIndex, uint256 endIndex)
        internal
        pure
        returns (string memory result)
    {
        bytes memory strBytes = bytes(str);
        if (startIndex >= strBytes.length || startIndex >= endIndex) {
            return "";
        }

        uint256 actualEndIndex = endIndex > strBytes.length ? strBytes.length : endIndex;
        bytes memory resultBytes = new bytes(actualEndIndex - startIndex);

        for (uint256 i = startIndex; i < actualEndIndex; i++) {
            resultBytes[i - startIndex] = strBytes[i];
        }

        return string(resultBytes);
    }

    /**
     * @notice Parses the deployedContracts.json file to extract contract addresses
     * @dev Reads JSON file and extracts all contract addresses for verification
     */
    function parseDeploymentJSON() internal {
        string memory root = vm.projectRoot();
        string memory path = string.concat(root, "/script/deployments/deployedContracts.json");

        try vm.readFile(path) returns (string memory json) {
            console.log("Successfully read deployment JSON file");

            // Extract addresses with error handling
            try vm.parseJsonAddress(json, ".pricePrediction.vault") returns (address addr) {
                deploymentInfo.predictionVault = addr;
                console.log("Prediction Vault:", addr);
            } catch {
                console.log("Warning: Could not parse prediction vault address");
            }

            try vm.parseJsonAddress(json, ".pricePrediction.pool") returns (address addr) {
                deploymentInfo.predictionPool = addr;
                console.log("Prediction Pool:", addr);
            } catch {
                console.log("Warning: Could not parse prediction pool address");
            }

            try vm.parseJsonAddress(json, ".oddEven.vault") returns (address addr) {
                deploymentInfo.oddEvenVault = addr;
                console.log("OddEven Vault:", addr);
            } catch {
                console.log("Warning: Could not parse oddEven vault address");
            }

            try vm.parseJsonAddress(json, ".oddEven.pool") returns (address addr) {
                deploymentInfo.oddEvenPool = addr;
                console.log("OddEven Pool:", addr);
            } catch {
                console.log("Warning: Could not parse oddEven pool address");
            }

            try vm.parseJsonAddress(json, ".pricePrediction.usdt") returns (address addr) {
                deploymentInfo.usdt = addr;
                console.log("USDT:", addr);
            } catch {
                console.log("Warning: Could not parse USDT address");
            }

            try vm.parseJsonAddress(json, ".pricePrediction.btcPriceFeed") returns (address addr) {
                deploymentInfo.btcPriceFeed = addr;
                console.log("BTC Price Feed:", addr);
            } catch {
                console.log("Warning: Could not parse BTC price feed address");
            }
        } catch {
            console.log("Error: Could not read deployedContracts.json");
            console.log("Make sure the file exists at:", path);
            revert("Deployment JSON file not found");
        }
    }

    /**
     * @notice Verifies a single contract on the block explorer
     * @param contractAddress The address of the contract to verify
     * @param contractName The name of the contract for logging
     * @param contractPath The path to the contract source file
     * @dev Uses forge verify-contract command with proper API key handling
     */
    function verifyContract(address contractAddress, string memory contractName, string memory contractPath) internal {
        console.log("");
        console.log("===========================================");
        console.log("Verifying:", contractName);
        console.log("Address:", contractAddress);
        console.log("Contract Path:", contractPath);
        console.log("===========================================");

        (string memory apiKey, string memory networkName) = getNetworkApiKey();

        if (bytes(apiKey).length == 0) {
            console.log("[ERROR] No API key available for", networkName);
            console.log("Skipping verification for:", contractName);
            return;
        }

        // Determine RPC URL based on chain ID
        string memory rpcUrl;
        if (block.chainid == 97) {
            rpcUrl = "bsc";
        } else if (block.chainid == 56) {
            rpcUrl = "bsc";
        } else if (block.chainid == 1) {
            rpcUrl = "mainnet";
        } else if (block.chainid == 11155111) {
            rpcUrl = "sepolia";
        } else {
            rpcUrl = "bsc"; // Default fallback
        }

        // Build forge verify-contract command
        string[] memory cmd = new string[](8);
        cmd[0] = "forge";
        cmd[1] = "verify-contract";
        cmd[2] = vm.toString(contractAddress);
        cmd[3] = contractPath;
        cmd[4] = "--rpc-url";
        cmd[5] = rpcUrl;
        cmd[6] = "--etherscan-api-key";
        cmd[7] = apiKey;

        console.log("Executing verification command...");
        console.log("RPC URL:", rpcUrl);
        console.log("Using API key: [HIDDEN]");

        try vm.ffi(cmd) returns (bytes memory result) {
            string memory resultStr = string(result);
            console.log("[SUCCESS] Verification completed for:", contractName);

            // Check if result contains success indicators
            if (bytes(resultStr).length > 0) {
                console.log("Verification result:");
                console.log(resultStr);
            }

            console.log("Contract should now be verified on the block explorer");
        } catch Error(string memory reason) {
            console.log("[ERROR] Verification failed for:", contractName);
            console.log("Reason:", reason);
            console.log("");
            console.log("Possible solutions:");
            console.log("1. Check if your API key is valid and active");
            console.log("2. Verify the contract path is correct");
            console.log("3. Ensure the contract is properly compiled");
            console.log("4. Check if the contract is already verified");
            console.log("5. Try manual verification on the block explorer");
        } catch (bytes memory lowLevelData) {
            console.log("[ERROR] Verification failed for:", contractName);
            console.log("Low-level error occurred");
            console.logBytes(lowLevelData);

            // Try to decode common error messages
            if (lowLevelData.length > 0) {
                string memory errorStr = string(lowLevelData);
                console.log("Error details:", errorStr);

                // Check for common API key errors
                if (bytes(errorStr).length > 0) {
                    console.log("This might be an API key issue. Please:");
                    console.log("1. Verify your API key is correct");
                    console.log("2. Check if your API key has sufficient quota");
                    console.log("3. Ensure your API key is activated");
                }
            }
        }

        console.log("===========================================");
    }

    /**
     * @notice Displays verification configuration and requirements
     * @dev Shows which contracts will be verified and API key status
     */
    function displayVerificationConfig() internal pure {
        console.log("Contract Verification Script");
        console.log("======================================================");

        console.log("Verification Configuration:");
        console.log("- Prediction Vault:", VERIFY_PREDICTION_VAULT ? "[VERIFY]" : "[SKIP]");
        console.log("- Prediction Pool:", VERIFY_PREDICTION_POOL ? "[VERIFY]" : "[SKIP]");
        console.log("- OddEven Vault:", VERIFY_ODDEVEN_VAULT ? "[VERIFY]" : "[SKIP]");
        console.log("- OddEven Pool:", VERIFY_ODDEVEN_POOL ? "[VERIFY]" : "[SKIP]");
        console.log("- BTC Price Feed:", VERIFY_BTC_PRICE_FEED ? "[VERIFY]" : "[SKIP]");
        console.log("======================================================");
    }

    /**
     * @notice Verifies selected contracts based on the bool flags
     * @dev Only verifies contracts where the corresponding flag is true
     */
    function verifySelectedContracts() internal {
        console.log("Starting contract verification...");

        uint256 verifiedCount = 0;
        uint256 skippedCount = 0;
        uint256 errorCount = 0;

        // Verify Prediction Vault
        if (VERIFY_PREDICTION_VAULT && deploymentInfo.predictionVault != address(0)) {
            verifyContract(deploymentInfo.predictionVault, "Prediction Vault", "src/core/Vault.sol:Vault");
            verifiedCount++;
        } else if (VERIFY_PREDICTION_VAULT) {
            console.log("[ERROR] Prediction Vault address not found");
            errorCount++;
        } else {
            console.log("[SKIP] Skipping Prediction Vault verification");
            skippedCount++;
        }

        // Verify Prediction Pool
        if (VERIFY_PREDICTION_POOL && deploymentInfo.predictionPool != address(0)) {
            verifyContract(
                deploymentInfo.predictionPool,
                "Bitcoin Price Prediction Pool",
                "src/core/BitcoinPricePredictionPool.sol:BitcoinPricePredictionPool"
            );
            verifiedCount++;
        } else if (VERIFY_PREDICTION_POOL) {
            console.log("[ERROR] Prediction Pool address not found");
            errorCount++;
        } else {
            console.log("[SKIP] Skipping Prediction Pool verification");
            skippedCount++;
        }

        // Verify OddEven Vault
        if (VERIFY_ODDEVEN_VAULT && deploymentInfo.oddEvenVault != address(0)) {
            verifyContract(deploymentInfo.oddEvenVault, "OddEven Vault", "src/core/Vault.sol:Vault");
            verifiedCount++;
        } else if (VERIFY_ODDEVEN_VAULT) {
            console.log("[ERROR] OddEven Vault address not found");
            errorCount++;
        } else {
            console.log("[SKIP] Skipping OddEven Vault verification");
            skippedCount++;
        }

        // Verify OddEven Pool
        if (VERIFY_ODDEVEN_POOL && deploymentInfo.oddEvenPool != address(0)) {
            verifyContract(
                deploymentInfo.oddEvenPool,
                "Bitcoin OddEven Betting Pool",
                "src/core/BitcoinOddEvenBettingPool.sol:BitcoinOddEvenBettingPool"
            );
            verifiedCount++;
        } else if (VERIFY_ODDEVEN_POOL) {
            console.log("[ERROR] OddEven Pool address not found");
            errorCount++;
        } else {
            console.log("[SKIP] Skipping OddEven Pool verification");
            skippedCount++;
        }

        // Verify BTC Price Feed
        if (VERIFY_BTC_PRICE_FEED && deploymentInfo.btcPriceFeed != address(0)) {
            verifyContract(
                deploymentInfo.btcPriceFeed, "BTC Price Feed", "src/mock/MockBTCPriceFeed.sol:MockBTCPriceFeed"
            );
            verifiedCount++;
        } else if (VERIFY_BTC_PRICE_FEED) {
            console.log("[ERROR] BTC Price Feed address not found");
            errorCount++;
        } else {
            console.log("[SKIP] Skipping BTC Price Feed verification");
            skippedCount++;
        }

        console.log("");
        console.log("============================================================");
        console.log("VERIFICATION SUMMARY");
        console.log("============================================================");
        console.log("- Attempted to verify:", verifiedCount, "contracts");
        console.log("- Skipped:", skippedCount, "contracts");
        console.log("- Errors:", errorCount, "contracts");
        console.log("============================================================");
    }

    /**
     * @notice Main execution function
     * @dev Validates API key, reads deployment JSON and verifies selected contracts
     */
    function run() external {
        // Display verification configuration
        displayVerificationConfig();

        // Validate API key first
        if (!validateApiKey()) {
            console.log("");
            console.log("VERIFICATION ABORTED: Invalid or missing API key");
            console.log("Please follow the setup instructions above");
            return;
        }

        // Parse deployment information from JSON
        parseDeploymentJSON();

        // Verify selected contracts
        verifySelectedContracts();

        console.log("");
        console.log("Verification script completed!");
        console.log("Check the block explorer to confirm successful verifications");
    }
}
