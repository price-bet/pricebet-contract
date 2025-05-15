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
     * @notice Executes the deployment of two Vaults and their respective pools, then serializes info to JSON.
     */
    function run() external {
        // Forge automatically calls setUp()

        // Output deployment configuration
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

        vm.startBroadcast(deployerPrivateKey);
        usdtAddress = deployOrGetUSDT();
        console.log("USDT Address:", usdtAddress);

        btcPriceFeed = deployOrGetBTCPriceFeed();
        console.log("btcPriceFeed Address:", btcPriceFeed);

        // --- Deploy Vault and Pool for Bitcoin Price Prediction ---
        Vault vPrediction = new Vault();
        predictionVault = address(vPrediction);
        console.log("PricePrediction Vault deployed at:", predictionVault);

        BitcoinPricePredictionPool prediction = new BitcoinPricePredictionPool();
        pricePredictionPool = address(prediction);
        console.log("BitcoinPricePredictionPool deployed at:", pricePredictionPool);

        // Initialize Prediction Vault and Pool
        prediction.initialize(owner, predictionVault, usdtAddress, minBetAmountPrice, btcPriceFeed);
        vPrediction.initialize(usdtAddress, pricePredictionPool);
        console.log("PricePrediction Pool initialized with minBetAmount:", minBetAmountPrice);

        // --- Deploy Vault and Pool for Odd-Even Betting ---
        Vault vOddEven = new Vault();
        oddEvenVault = address(vOddEven);
        console.log("OddEven Vault deployed at:", oddEvenVault);

        BitcoinOddEvenBettingPool oePool = new BitcoinOddEvenBettingPool();
        oddEvenPool = address(oePool);
        console.log("BitcoinOddEvenBettingPool deployed at:", oddEvenPool);

        // Initialize Odd-Even Vault and Pool
        oePool.initialize(
            owner, usdtAddress, oddEvenVault, feePercentage, referralBetPercentage, minBetAmountOddEven, btcPriceFeed
        );
        vOddEven.initialize(usdtAddress, oddEvenPool);
        console.log("OddEven Pool initialized with minBetAmount:", minBetAmountOddEven);

        vm.stopBroadcast();

        // --- Create and write JSON output with proper formatting ---
        string memory contractsJson = string(
            abi.encodePacked(
                "{\n",
                '  "pricePrediction": {\n',
                '    "vault": "',
                vm.toString(predictionVault),
                '",\n',
                '    "pool": "',
                vm.toString(pricePredictionPool),
                '",\n',
                '    "usdt": "',
                vm.toString(usdtAddress),
                '",\n',
                '    "btcPriceFeed": "',
                vm.toString(btcPriceFeed),
                '",\n',
                '    "currentInitialPoolAmount": ',
                vm.toString(currentInitialPoolAmount),
                ",\n",
                '    "minBetAmount": ',
                vm.toString(minBetAmountPrice),
                "\n",
                "  },\n",
                '  "oddEven": {\n',
                '    "vault": "',
                vm.toString(oddEvenVault),
                '",\n',
                '    "pool": "',
                vm.toString(oddEvenPool),
                '",\n',
                '    "usdt": "',
                vm.toString(usdtAddress),
                '",\n',
                '    "feePercentage": ',
                vm.toString(feePercentage),
                ",\n",
                '    "referralBetPercentage": ',
                vm.toString(referralBetPercentage),
                ",\n",
                '    "minBetAmount": ',
                vm.toString(minBetAmountOddEven),
                "\n",
                "  }\n",
                "}"
            )
        );

        // Write the formatted JSON to file
        vm.writeFile("script/deployments/deployedContracts.json", contractsJson);

        // --- Output deployment summary and next steps ---
        console.log("------------------------");
        console.log("Deployment Successful!");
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
    }
}
