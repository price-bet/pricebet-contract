pragma solidity ^0.8.20;

import "../src/core/Vault.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "./BaseDeployScript.sol";
/**
 * @title DeployPricePredictionPoolScript
 * @notice Deploys Vault and BitcoinPricePredictionPool contracts
 * @dev Extends BaseDeployScript to reuse shared setup logic
 */

contract DeployPricePredictionPoolScript is BaseDeployScript {
    address public vaultAddress;
    uint256 public currentInitialPoolAmount;
    uint256 public minBetAmount;

    /**
     * @notice Reads environment variables and sets up deployment parameters
     * @dev Only reads environment variables without performing any deployments
     */
    function setUp() public virtual override {
        super.setUp();

        // Only read environment variables, don't deploy
        vaultAddress = vm.envOr("VAULT_ADDRESS", address(0));
        // Read or set default values for initial pool amount and minimum bet amount
        currentInitialPoolAmount = vm.envOr("INITIAL_POOL_AMOUNT", uint256(2000 * 1e6)); // 2000 USDT default
        minBetAmount = vm.envOr("MIN_BET_AMOUNT", uint256(1 * 1e6)); // 1 USDT default
    }
    /**
     * @notice Deploys or retrieves the Vault contract
     * @dev Should be called from the run() function to avoid duplicate deployments
     */

    function deployOrGetVault() internal {
        if (vaultAddress == address(0)) {
            console.log("No VAULT_ADDRESS provided. Deploying Vault...");
            Vault vault = new Vault();
            vaultAddress = address(vault);
            console.log("Vault deployed at:", vaultAddress);
            vm.makePersistent(vaultAddress);
        }
    }

    /**
     * @notice Executes the deployment process with correct initialization sequence
     * @dev Main entry point for the deployment script
     */
    function run() external {
        // Forge automatically calls setUp(), so we don't need to call it again here
        vm.startBroadcast(deployerPrivateKey);
        // Deploy or get USDT
        usdtAddress = deployOrGetUSDT();
        try MockUSDT(usdtAddress).symbol() returns (string memory symbol) {
            console.log("USDT symbol verified:", symbol);
        } catch {
            revert("USDT contract is not accessible");
        }
        // Deploy or get Vault
        deployOrGetVault();

        // Output deployment configuration
        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("Deployer:", deployer);
        console.log("Owner:", owner);
        console.log("USDT Address:", usdtAddress);
        console.log("Vault Address:", vaultAddress);
        console.log("Minimum Bet Amount:", minBetAmount);

        // Deploy BitcoinPricePredictionPool
        BitcoinPricePredictionPool pool = new BitcoinPricePredictionPool();
        vm.makePersistent(address(pool));

        // Initialize Pool contract
        address _btcPriceFeed = 0x1b44F3514812d835EB1BDB0acB33d3fA3351Ee43;
        pool.initialize(owner, vaultAddress, usdtAddress, minBetAmount, _btcPriceFeed, deployer);

        // Initialize Vault contract
        if (Vault(vaultAddress).poolManager() == address(0)) {
            Vault(vaultAddress).initialize(usdtAddress, address(pool));
            console.log("Vault initialized with poolManager:", address(pool));
        }

        // Mint enough USDT to deployer if using mock
        if (MockUSDT(usdtAddress).balanceOf(deployer) < currentInitialPoolAmount * 10) {
            MockUSDT(usdtAddress).mint(deployer, currentInitialPoolAmount * 100);
        }

        // Approve pool contract to spend USDT if needed
        IERC20 usdt = IERC20(usdtAddress);
        uint256 allowance = usdt.allowance(deployer, address(pool));
        if (allowance < currentInitialPoolAmount) {
            usdt.approve(address(pool), currentInitialPoolAmount);
        }

        vm.stopBroadcast();

        // Output deployed contract addresses and next steps
        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("Vault deployed at:", vaultAddress);
        console.log("BitcoinPricePredictionPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contracts on block explorer.");
        console.log("2. Call replenishPool() if initial funding wasn't completed.");
        console.log("3. Monitor the first round to ensure it starts correctly.");
    }
}
