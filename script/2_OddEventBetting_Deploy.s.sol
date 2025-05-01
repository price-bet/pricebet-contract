pragma solidity ^0.8.20;

import "../src/core/Vault.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./BaseScript.sol";
/**
 * @title DeployOddEvenPoolScript
 * @notice Deploys Vault and BitcoinOddEvenBettingPool contracts, using shared setup from BaseDeployScript.
 */

contract DeployOddEvenPoolScript is BaseDeployScript {
    address public vaultAddress;
    uint256 public minBetAmount;
    uint256 public feePercentage;
    uint256 public referralPercentage;

    /**
     * @notice Reads environment variables and sets up deployment parameters.
     *         Deploys Vault if not provided.
     */
    function setUp() public virtual override {
        super.setUp();

        // Read or deploy Vault contract
        vaultAddress = vm.envOr("VAULT_ADDRESS", address(0));
        if (vaultAddress == address(0)) {
            console.log("No VAULT_ADDRESS provided. Deploying Vault...");
            Vault vault = new Vault();
            vaultAddress = address(vault);
            console.log("Vault deployed at:", vaultAddress);
        }

        // Read minimum bet amount from environment, default to 1 USDT (6 decimals)
        minBetAmount = vm.envOr("MIN_BET_AMOUNT", uint256(1 * 1e6));

        // Read platform fee percentage (basis points), default to 5.00%
        feePercentage = vm.envOr("FEE_PERCENTAGE", uint256(500));

        // Read referral reward percentage (basis points), default to 5.00%
        referralPercentage = vm.envOr("REFERRAL_PERCENTAGE", uint256(500));
    }

    /**
     * @notice Executes the deployment and initialization of the betting pool and its dependencies.
     */
    function run() external {
        setUp();
        // vm.selectFork(clientChain);

        // Output deployment configuration
        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("Deployer:", deployer);
        console.log("Owner:", owner);
        console.log("USDT Address:", usdtAddress);
        console.log("Vault Address:", vaultAddress);
        console.log("Minimum Bet Amount:", minBetAmount);
        console.log("Fee Percentage (basis points):", feePercentage);
        console.log("Referral Percentage (basis points):", referralPercentage);

        // Start broadcasting transactions using the deployer's private key
        vm.startBroadcast(deployerPrivateKey);

        // Deploy the BitcoinOddEvenBettingPool contract
        BitcoinOddEvenBettingPool pool = new BitcoinOddEvenBettingPool();

        // Initialize the pool contract with the required parameters
        pool.initialize(owner, usdtAddress, vaultAddress, feePercentage, referralPercentage);

        // Initialize the Vault contract if not already initialized
        if (Vault(vaultAddress).poolManager() == address(0)) {
            Vault(vaultAddress).initialize(usdtAddress, address(pool));
            console.log("Vault initialized with poolManager:", address(pool));
        }

        vm.stopBroadcast();

        // Output deployment results and next steps
        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("USDT deployed at:", usdtAddress);
        console.log("Vault deployed at:", vaultAddress);
        console.log("BitcoinOddEvenBettingPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contracts on block explorer.");
        console.log("2. Check pool and vault state to ensure initialization and round creation.");
        console.log("3. Configure admin accounts and test betting and settlement flows.");
    }
}
