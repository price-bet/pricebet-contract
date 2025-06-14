// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/core/Vault.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./BaseDeployScript.sol";

/**
 * @title DeployBothScript
 * @notice Deploys two independent Vault contracts for different pools, sharing the same USDT address.
 *         Outputs all deployment information to script/deployments/deployedContracts.json.
 * @dev This script handles the complete deployment workflow including validation and JSON generation
 */
contract DeployBothScript is BaseDeployScript {
    /// @notice Address of the Vault contract for the price prediction pool
    address public predictionVault;
    /// @notice Address of the Vault contract for the odd/even pool
    address public oddEvenVault;
    /// @notice Address of the price prediction pool contract
    address public pricePredictionPool;
    /// @notice Address of the odd/even pool contract
    address public oddEvenPool;

    /// @notice Initial pool amount for the price prediction pool
    uint256 public currentInitialPoolAmount;
    /// @notice Minimum bet amount for the price prediction pool
    uint256 public minBetAmountPrice;
    /// @notice Minimum bet amount for the odd/even pool
    uint256 public minBetAmountOddEven;
    /// @notice Fee percentage (basis points) for the odd/even pool
    uint256 public feePercentage;
    /// @notice Referral percentage (basis points) for the odd/even pool
    uint256 public referralBetPercentage;

    /**
     * @notice Reads environment variables and sets up deployment parameters.
     *         Sets different minBetAmount for each pool type.
     * @dev Initializes all configuration parameters with default values or environment overrides
     */
    function setUp() public virtual override {
        super.setUp();

        // Set default values or read from environment variables
        currentInitialPoolAmount = vm.envOr("INITIAL_POOL_AMOUNT", uint256(2000 * 1e6)); // 2000 USDT default
        minBetAmountPrice = 1 * 1e6; // 1 USDT for price prediction pool
        minBetAmountOddEven = 5 * 1e6; // 5 USDT for odd/even pool
        feePercentage = vm.envOr("FEE_PERCENTAGE", uint256(500)); // 5.00% default
        referralBetPercentage = vm.envOr("REFERRAL_PERCENTAGE", uint256(500)); // 5.00% default
    }

    /**
     * @notice Validates all deployed contracts before generating JSON output
     * @dev Ensures all contracts are properly deployed and initialized with non-zero addresses
     */
    function validateDeployments() internal view {
        require(predictionVault != address(0), "PredictionVault deployment failed");
        require(oddEvenVault != address(0), "OddEvenVault deployment failed");
        require(pricePredictionPool != address(0), "PricePredictionPool deployment failed");
        require(oddEvenPool != address(0), "OddEvenPool deployment failed");
        require(usdtAddress != address(0), "USDT deployment failed");
        require(btcPriceFeed != address(0), "BTC price feed deployment failed");

        console.log("All deployments validated successfully");
    }

    /**
     * @notice Generates the price prediction pool section of the JSON output
     * @dev Creates properly formatted JSON for the prediction pool configuration
     * @return JSON string containing prediction pool deployment information
     */
    function generatePredictionSection() internal view returns (string memory) {
        // Split into smaller parts to avoid stack depth
        string memory part1 = string(
            abi.encodePacked(
                '  "pricePrediction": {\n',
                '    "vault": "',
                vm.toString(predictionVault),
                '",\n'
            )
        );
        
        string memory part2 = string(
            abi.encodePacked(
                '    "pool": "',
                vm.toString(pricePredictionPool),
                '",\n',
                '    "usdt": "',
                vm.toString(usdtAddress),
                '",\n'
            )
        );
        
        string memory part3 = string(
            abi.encodePacked(
                '    "btcPriceFeed": "',
                vm.toString(btcPriceFeed),
                '",\n'
            )
        );
        
        string memory part4 = string(
            abi.encodePacked(
                '    "currentInitialPoolAmount": ',
                vm.toString(currentInitialPoolAmount),
                ",\n",
                '    "minBetAmount": ',
                vm.toString(minBetAmountPrice),
                "\n",
                "  }"
            )
        );
        
        return string(abi.encodePacked(part1, part2, part3, part4));
    }

    /**
     * @notice Generates the odd-even pool section of the JSON output
     * @dev Creates properly formatted JSON for the odd-even pool configuration
     * @return JSON string containing odd-even pool deployment information
     */
    function generateOddEvenSection() internal view returns (string memory) {
        // Split into smaller parts to avoid stack depth
        string memory part1 = string(
            abi.encodePacked(
                '  "oddEven": {\n',
                '    "vault": "',
                vm.toString(oddEvenVault),
                '",\n'
            )
        );
        
        string memory part2 = string(
            abi.encodePacked(
                '    "pool": "',
                vm.toString(oddEvenPool),
                '",\n',
                '    "usdt": "',
                vm.toString(usdtAddress),
                '",\n'
            )
        );
        
        string memory part3 = string(
            abi.encodePacked(
                '    "btcPriceFeed": "',
                vm.toString(btcPriceFeed),
                '",\n',
                '    "feePercentage": ',
                vm.toString(feePercentage),
                ",\n"
            )
        );
        
        string memory part4 = string(
            abi.encodePacked(
                '    "referralBetPercentage": ',
                vm.toString(referralBetPercentage),
                ",\n",
                '    "minBetAmount": ',
                vm.toString(minBetAmountOddEven),
                "\n",
                "  }"
            )
        );
        
        return string(abi.encodePacked(part1, part2, part3, part4));
    }

    /**
     * @notice Generates metadata section for the JSON output
     * @dev Includes deployment timestamp, block information, and deployer details
     * @return JSON string containing deployment metadata
     */
    function generateMetadataSection() internal view returns (string memory) {
        // Split into smaller parts to avoid stack depth
        string memory part1 = string(
            abi.encodePacked(
                '  "metadata": {\n',
                '    "deploymentTimestamp": ',
                vm.toString(block.timestamp),
                ",\n"
            )
        );
        
        string memory part2 = string(
            abi.encodePacked(
                '    "blockNumber": ',
                vm.toString(block.number),
                ",\n",
                '    "deployer": "',
                vm.toString(deployer),
                '",\n'
            )
        );
        
        string memory part3 = string(
            abi.encodePacked(
                '    "owner": "',
                vm.toString(owner),
                '",\n',
                '    "chainId": ',
                vm.toString(block.chainid),
                "\n",
                "  }"
            )
        );
        
        return string(abi.encodePacked(part1, part2, part3));
    }

    /**
     * @notice Generate deployment JSON with proper structure and error handling
     * @dev Creates properly formatted JSON output for deployment information without metadata
     * @return Complete JSON string with all deployment information
     */
    function generateDeploymentJSON() internal view returns (string memory) {
        // Get sections separately to avoid stack depth
        string memory predictionSection = generatePredictionSection();
        string memory oddEvenSection = generateOddEvenSection();
        
        // Combine sections
        return string(abi.encodePacked("{\n", predictionSection, ",\n", oddEvenSection, "\n}"));
    }

    /**
     * @notice Enhanced JSON generation with metadata
     * @dev Includes deployment timestamp and network information alongside contract data
     * @return Complete JSON string with deployment information and metadata
     */
    function generateEnhancedJSON() internal view returns (string memory) {
        // Get sections separately to avoid stack depth
        string memory predictionSection = generatePredictionSection();
        string memory oddEvenSection = generateOddEvenSection();
        string memory metadata = generateMetadataSection();
        
        return string(abi.encodePacked("{\n", predictionSection, ",\n", oddEvenSection, ",\n", metadata, "\n}"));
    }

    /**
     * @notice Deploys and initializes the price prediction pool and its vault
     * @dev Handles the complete deployment workflow for prediction pool
     */
    function deployPredictionPool() internal {
        console.log("Deploying Price Prediction Pool...");

        // Deploy Vault for price prediction
        Vault vPrediction = new Vault();
        predictionVault = address(vPrediction);
        console.log("PricePrediction Vault deployed at:", predictionVault);

        // Deploy BitcoinPricePredictionPool
        BitcoinPricePredictionPool prediction = new BitcoinPricePredictionPool();
        pricePredictionPool = address(prediction);
        console.log("BitcoinPricePredictionPool deployed at:", pricePredictionPool);

        // Initialize Prediction Pool and Vault
        prediction.initialize(owner, predictionVault, usdtAddress, minBetAmountPrice, btcPriceFeed);
        vPrediction.initialize(usdtAddress, pricePredictionPool);
        console.log("PricePrediction Pool initialized with minBetAmount:", minBetAmountPrice);
    }

    /**
     * @notice Deploys and initializes the odd-even betting pool and its vault
     * @dev Handles the complete deployment workflow for odd-even pool
     */
    function deployOddEvenPool() internal {
        console.log("Deploying Odd-Even Pool...");

        // Deploy Vault for odd-even betting
        Vault vOddEven = new Vault();
        oddEvenVault = address(vOddEven);
        console.log("OddEven Vault deployed at:", oddEvenVault);

        // Deploy BitcoinOddEvenBettingPool
        BitcoinOddEvenBettingPool oePool = new BitcoinOddEvenBettingPool();
        oddEvenPool = address(oePool);
        console.log("BitcoinOddEvenBettingPool deployed at:", oddEvenPool);

        // Initialize Odd-Even Pool and Vault
        oePool.initialize(
            owner, usdtAddress, oddEvenVault, feePercentage, referralBetPercentage, minBetAmountOddEven, btcPriceFeed
        );
        vOddEven.initialize(usdtAddress, oddEvenPool);
        console.log("OddEven Pool initialized with minBetAmount:", minBetAmountOddEven);
    }

    /**
     * @notice Outputs the deployment configuration to console
     * @dev Displays all configuration parameters before deployment begins
     */
    function outputDeploymentConfiguration() internal view {
        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("Deployer:", deployer);
        console.log("Owner:", owner);
        console.log("Initial Pool Amount:", currentInitialPoolAmount);
        console.log("MinBetAmount (Price):", minBetAmountPrice);
        console.log("MinBetAmount (OddEven):", minBetAmountOddEven);
        console.log("Fee Percentage (basis points):", feePercentage);
        console.log("Referral Percentage (basis points):", referralBetPercentage);
        console.log("------------------------");
    }

    /**
     * @notice Outputs the deployment summary to console
     * @dev Displays all deployed contract addresses and next steps
     */
    function outputDeploymentSummary() internal view {
        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("Owner Address:", owner);
        console.log("Deployer Address:", deployer);
        console.log("USDT Address:", usdtAddress);
        console.log("btcPriceFeed:", btcPriceFeed);
        console.log("PricePrediction Vault:", predictionVault);
        console.log("PricePrediction Pool:", pricePredictionPool);
        console.log("OddEven Vault:", oddEvenVault);
        console.log("OddEven Pool:", oddEvenPool);
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contracts on block explorer.");
        console.log("2. Call replenishPool() if initial funding wasn't completed.");
        console.log("3. Test betting and settlement flows.");
        console.log("4. Set up automation upkeep registration.");
        console.log("5. Configure pool parameters if needed.");
    }

    /**
     * @notice Writes deployment information to JSON file and verifies the write operation
     * @dev Creates JSON files without using external commands (no FFI dependency)
     */
    function writeAndVerifyJSON() internal {
        // Generate and write standard JSON
        string memory contractsJson = generateDeploymentJSON();
        // Try to write the file - if directory doesn't exist, it will be created automatically by forge
        try vm.writeFile("script/deployments/deployedContracts.json", contractsJson) {
            console.log("Standard JSON file written successfully");
        } catch {
            console.log("Warning: Could not write to script/deployments/, writing to root directory");
            vm.writeFile("deployedContracts.json", contractsJson);
        }
        // Verify JSON was written correctly by reading it back
        try vm.readFile("script/deployments/deployedContracts.json") returns (string memory writtenJson) {
            console.log("JSON file verified successfully");
            console.log("File size:", bytes(writtenJson).length, "bytes");
        } catch {
            try vm.readFile("deployedContracts.json") returns (string memory writtenJson) {
                console.log("JSON file verified successfully (root directory)");
                console.log("File size:", bytes(writtenJson).length, "bytes");
            } catch {
                console.log("Could not verify JSON file write");
            }
        }
        // Also write enhanced JSON with metadata
        string memory enhancedJson = generateEnhancedJSON();
        try vm.writeFile("script/deployments/deployedContractsWithMetadata.json", enhancedJson) {
            console.log("Enhanced JSON with metadata written successfully");
        } catch {
            console.log("Warning: Writing enhanced JSON to root directory");
            vm.writeFile("deployedContractsWithMetadata.json", enhancedJson);
        }
    }
    /**
     * @notice Alternative method to ensure directory exists using only Forge built-ins
     * @dev Uses vm.writeFile with a dummy file to create directory structure
     */

    function ensureDirectoryExists() internal {
        try vm.writeFile("script/deployments/.gitkeep", "") {
            console.log("Deployment directory verified/created");
        } catch {
            console.log("Directory creation failed, will write to root");
        }
    }

    /**
     * @notice Executes the deployment of two Vaults and their respective pools, then serializes info to JSON.
     * @dev Main deployment function that orchestrates the entire deployment process
     */
    function run() external {
        // Forge automatically calls setUp()

        // Output deployment configuration
        outputDeploymentConfiguration();

        // Ensure deployment directory exists (without FFI)
        ensureDirectoryExists();
        vm.startBroadcast(deployerPrivateKey);

        // Deploy shared infrastructure
        usdtAddress = deployOrGetUSDT();
        console.log("USDT Address:", usdtAddress);

        btcPriceFeed = deployOrGetBTCPriceFeed();
        console.log("btcPriceFeed Address:", btcPriceFeed);

        // Deploy price prediction pool and vault
        deployPredictionPool();

        // Deploy odd-even betting pool and vault
        deployOddEvenPool();

        vm.stopBroadcast();

        // Validate all deployments
        validateDeployments();

        // Write deployment information to JSON files
        writeAndVerifyJSON();

        // Output deployment summary and next steps
        outputDeploymentSummary();
    }
}
