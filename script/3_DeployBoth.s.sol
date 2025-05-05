// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/core/Vault.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./BaseScript.sol";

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
    uint256 public initialPoolAmount;
    /// @notice Minimum bet amount for the price prediction pool
    uint256 public minBetAmountPrice;
    /// @notice Minimum bet amount for the odd/even pool
    uint256 public minBetAmountOddEven;
    /// @notice Fee percentage (basis points) for the odd/even pool
    uint256 public feePercentage;
    /// @notice Referral percentage (basis points) for the odd/even pool
    uint256 public referralPercentage;

    /**
     * @notice Reads environment variables and sets up deployment parameters.
     *         Sets different minBetAmount for each pool type.
     */
    function setUp() public virtual override {
        super.setUp();

        // Set default values or read from environment variables
        initialPoolAmount = vm.envOr("INITIAL_POOL_AMOUNT", uint256(2000 * 1e6)); // 2000 USDT default
        minBetAmountPrice = 1 * 1e6; // 1 USDT for price prediction pool
        minBetAmountOddEven = 5 * 1e6; // 5 USDT for odd/even pool
        feePercentage = vm.envOr("FEE_PERCENTAGE", uint256(500)); // 5.00% default
        referralPercentage = vm.envOr("REFERRAL_PERCENTAGE", uint256(500)); // 5.00% default
    }

    /**
     * @notice Executes the deployment of two Vaults and their respective pools, then serializes info to JSON.
     */
    function run() external {
        setUp();
        vm.selectFork(clientChain);

        // Output deployment configuration
        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("Deployer:", deployer);
        console.log("Owner:", owner);
        console.log("USDT Address:", usdtAddress);
        console.log("Initial Pool Amount:", initialPoolAmount);
        console.log("MinBetAmount (Price):", minBetAmountPrice);
        console.log("MinBetAmount (OddEven):", minBetAmountOddEven);
        console.log("Fee Percentage (basis points):", feePercentage);
        console.log("Referral Percentage (basis points):", referralPercentage);

        vm.startBroadcast(deployerPrivateKey);

        // --- Deploy Vault and Pool for Bitcoin Price Prediction ---
        Vault vPrediction = new Vault();
        predictionVault = address(vPrediction);

        BitcoinPricePredictionPool prediction = new BitcoinPricePredictionPool();
        pricePredictionPool = address(prediction);

        // Initialize Prediction Vault and Pool
        prediction.initialize(owner, predictionVault, usdtAddress, initialPoolAmount, minBetAmountPrice);
        vPrediction.initialize(usdtAddress, pricePredictionPool);

        // --- Deploy Vault and Pool for Odd-Even Betting ---
        Vault vOddEven = new Vault();
        oddEvenVault = address(vOddEven);

        BitcoinOddEvenBettingPool oePool = new BitcoinOddEvenBettingPool();
        oddEvenPool = address(oePool);

        // Initialize Odd-Even Vault and Pool
        oePool.initialize(owner, usdtAddress, oddEvenVault, feePercentage, referralPercentage);
        vOddEven.initialize(usdtAddress, oddEvenPool);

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
                '    "initialPoolAmount": ',
                vm.toString(initialPoolAmount),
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
                '    "referralPercentage": ',
                vm.toString(referralPercentage),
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
