// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/core/Vault.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./BaseDeployScript.sol";
/**
 * @title DeployOddEvenPoolScript
 * @notice Deploys Vault and BitcoinOddEvenBettingPool contracts, using shared setup from BaseDeployScript.
 * @dev Includes enhanced validation and proper transaction sequencing to ensure successful deployment.
 */

contract DeployOddEvenPoolScript is BaseDeployScript {
    /// @notice Address of the Vault contract
    address public vaultAddress;
    /// @notice Minimum bet amount in USDT (with decimals)
    uint256 public minBetAmount;
    /// @notice Platform fee percentage in basis points (100 = 1%)
    uint256 public feePercentage;
    /// @notice Referral reward percentage in basis points (100 = 1%)
    uint256 public referralBetPercentage;
    /// @notice Address of the deployed pool contract
    address public poolAddress;

    /**
     * @notice Reads environment variables and sets up deployment parameters.
     * @dev Overrides BaseDeployScript.setUp() to include OddEven pool specific parameters.
     */
    function setUp() public virtual override {
        super.setUp();

        // Read or set default values for pool-specific parameters
        minBetAmount = vm.envOr("MIN_BET_AMOUNT", uint256(5 * 1e6)); // Default: 1 USDT
        referralBetPercentage = vm.envOr("REFERRAL_PERCENTAGE", uint256(500)); // Default: 5.00%
        // Read Vault address from environment if provided
        vaultAddress = vm.envOr("VAULT_ADDRESS", address(0));
    }
    /**
     * @notice Deploys a new Vault contract if not provided in environment
     * @dev Should be called within broadcast scope
     * @return The address of the deployed or existing Vault
     */

    function deployVault() internal returns (address) {
        if (vaultAddress == address(0)) {
            console.log("No VAULT_ADDRESS provided. Deploying new Vault...");
            Vault vault = new Vault();
            vaultAddress = address(vault);
            console.log("Vault deployed at:", vaultAddress);
        } else {
            console.log("Using existing Vault at:", vaultAddress);
            // Verify the contract exists
            address vaultAddressLocal = vaultAddress; // Create local variable for assembly
            uint256 codeSize;
            assembly {
                codeSize := extcodesize(vaultAddressLocal)
            }
            if (codeSize == 0) {
                revert("No contract found at the provided Vault address");
            }
        }
        return vaultAddress;
    }

    /**
     * @notice Executes the deployment and initialization of the betting pool and its dependencies.
     * @dev Main entry point for the deployment script
     */
    function run() external {
        // Forge automatically calls setUp()

        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("Deployer:", deployer);
        console.log("Owner:", owner);
        console.log("Minimum Bet Amount:", minBetAmount);
        console.log("Fee Percentage (basis points):", feePercentage);
        console.log("Referral Percentage (basis points):", referralBetPercentage);

        // Start broadcasting transactions using the deployer's private key
        vm.startBroadcast(deployerPrivateKey);

        // Deploy or get USDT contract
        usdtAddress = deployOrGetUSDT();
        console.log("USDT Address:", usdtAddress);
        btcPriceFeed = deployOrGetBTCPriceFeed();
        console.log("btcPriceFeed Address:", btcPriceFeed);
        // Deploy or get Vault contract
        address vault = deployVault();
        // Deploy the BitcoinOddEvenBettingPool contract
        BitcoinOddEvenBettingPool pool = new BitcoinOddEvenBettingPool();
        poolAddress = address(pool);
        console.log("BitcoinOddEvenBettingPool deployed at:", poolAddress);

        // Initialize the pool contract with the required parameters
        pool.initialize(
            owner, usdtAddress, vault, feePercentage, referralBetPercentage, minBetAmount, btcPriceFeed, deployer
        );
        console.log("Pool initialized with fee:", feePercentage, "basis points");
        console.log("Pool initialized with referral reward:", referralBetPercentage, "basis points");

        // Ensure deployer has enough USDT if using mock
        try MockUSDT(usdtAddress).balanceOf(deployer) returns (uint256 balance) {
            console.log("Deployer USDT balance:", balance / 10 ** 6, "USDT");
            // Mint additional USDT if needed for testing
            uint256 desiredBalance = 10000 * 10 ** 6; // 10,000 USDT
            if (balance < desiredBalance) {
                try MockUSDT(usdtAddress).mint(deployer, desiredBalance - balance) {
                    console.log("Minted additional USDT to deployer for testing");
                } catch {
                    console.log("Failed to mint additional USDT - might not be a MockUSDT contract");
                }
            }
        } catch {
            console.log("Failed to check deployer USDT balance");
        }

        vm.stopBroadcast();

        // Output deployment results and next steps
        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("USDT deployed at:", usdtAddress);
        console.log("Vault deployed at:", vaultAddress);
        console.log("BitcoinOddEvenBettingPool deployed at:", poolAddress);
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contracts on block explorer.");
        console.log("2. Check pool and vault state to ensure initialization and round creation.");
        console.log("3. Configure admin accounts and test betting and settlement flows.");
    }
}
