// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../test/mocks/MockUSDT.sol";
import "../test/mocks/MockOracle.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title BaseDeployScript
 * @notice Provides shared deployment logic and variables for pool deployment scripts, supporting multi-network and multi-key deployment.
 */
abstract contract BaseDeployScript is Script {
    // Shared deployment parameters
    string public clientChainRPC;
    uint256 public clientChain;
    uint256 public deployerPrivateKey;
    address public deployer;
    address public owner;
    address public btcPriceFeed;
    address public usdtAddress;
    address public automationRegistry;

    /**
     * @notice Reads environment variables and sets up common deployment parameters for the selected network.
     * @dev Network is selected via the NETWORK env variable (e.g. test, sepolia, bsc, polygon).
     */
    function setUp() public virtual {
        // Get target network, default to "test"
        string memory network = vm.envOr("NETWORK", string("test"));
        string memory prefix = _uppercase(network);
        // Compose variable names dynamically
        string memory rpcVar = string.concat(prefix, "_RPC_URL");
        string memory pkVar = string.concat(prefix, "_PRIVATE_KEY");
        string memory ownerPkVar = string.concat(prefix, "_OWNER_PRIVATE_KEY");
        string memory usdtVar = string.concat(prefix, "_USDT_ADDRESS");
        string memory btcFeedVar = string.concat(prefix, "_BTC_PRICE_FEED_ADDRESS");
        string memory automationVar = string.concat(prefix, "_AUTOMATION_REGISTRY");
        // Read RPC endpoint and create/select fork for testing
        clientChainRPC = vm.envString(rpcVar);
        clientChain = vm.createSelectFork(clientChainRPC);

        // Read deployer and owner private keys from environment
        deployerPrivateKey = vm.envUint(pkVar);
        deployer = vm.addr(deployerPrivateKey);

        // Optionally, support separate owner account
        uint256 ownerPrivateKey = vm.envOr(ownerPkVar, deployerPrivateKey);
        owner = vm.addr(ownerPrivateKey);

        // Only read environment variables, don't deploy
        usdtAddress = vm.envOr(usdtVar, address(0));
        if (usdtAddress != address(0)) {
            console.log("Using predefined USDT address:", usdtAddress);
            // Verify if the address has code
            uint256 codeSize;
            address usdtLocalAddress = usdtAddress;
            assembly {
                codeSize := extcodesize(usdtLocalAddress)
            }
            console.log("USDT address code size:", codeSize);
            if (codeSize == 0) {
                console.log("WARNING: Provided USDT address has no code!");
                // Reset to deploy a new one
                usdtAddress = address(0);
            }
        }

        btcPriceFeed = vm.envOr(btcFeedVar, address(0));
        if (btcPriceFeed != address(0)) {
            console.log("Using predefined BTC Price Feed address:", btcPriceFeed);
            // Verify if the address has code
            uint256 codeSize;
            address feedLocalAddress = btcPriceFeed;
            assembly {
                codeSize := extcodesize(feedLocalAddress)
            }
            console.log("BTC Price Feed address code size:", codeSize);
            if (codeSize == 0) {
                console.log("WARNING: Provided BTC Price Feed address has no code!");
                // Reset to deploy a new one
                btcPriceFeed = address(0);
            }
        }

        automationRegistry = vm.envOr(automationVar, address(0));
        if (automationRegistry != address(0)) {
            console.log("Using predefined Automation Registry address:", automationRegistry);
            // Verify if the address has code
            uint256 codeSize;
            address registryLocalAddress = automationRegistry;
            assembly {
                codeSize := extcodesize(registryLocalAddress)
            }
            console.log("Automation Registry address code size:", codeSize);
            if (codeSize == 0) {
                console.log("WARNING: Provided Automation Registry address has no code!");
                // Reset to owner
                automationRegistry = owner;
                console.log("Using owner address as Automation Registry:", automationRegistry);
            }
        }
    }

    /**
     * @notice Deploys or retrieves the USDT contract.
     * @dev Should be called from the run() function to avoid duplicate deployments.
     * @return The address of the USDT contract (either existing or newly deployed).
     */
    function deployOrGetUSDT() internal returns (address) {
        if (usdtAddress == address(0)) {
            console.log("No valid USDT_ADDRESS provided. Deploying MockUSDT for testing...");

            MockUSDT mockUsdt = new MockUSDT("Mock USDT", "USDT", 6);
            usdtAddress = address(mockUsdt);
            console.log("MockUSDT successfully deployed at:", usdtAddress);

            // Verify contract code exists
            uint256 codeSize;
            address usdtLocalAddress = usdtAddress;
            assembly {
                codeSize := extcodesize(usdtLocalAddress)
            }
            console.log("Deployed USDT code size:", codeSize);
            require(codeSize > 0, "Deployed USDT has no code");
            // Make the contract persistent
            vm.makePersistent(usdtAddress);
            // Mint tokens and verify functionality
            mockUsdt.mint(deployer, 1_000_000 * 1e6);
            console.log("Minted 1,000,000 USDT to deployer:", deployer);
            if (owner != deployer) {
                mockUsdt.mint(owner, 1_000_000 * 1e6);
                console.log("Minted 1,000,000 USDT to owner:", owner);
            }

            // Verify the deployment
            console.log("USDT symbol:", mockUsdt.symbol());
            console.log("USDT decimals:", mockUsdt.decimals());
            console.log("Initial supply:", mockUsdt.totalSupply());
            console.log("Deployer balance:", mockUsdt.balanceOf(deployer));
        } else {
            console.log("Using existing USDT at:", usdtAddress);
            vm.makePersistent(usdtAddress);
            // Verify the contract
            try MockUSDT(usdtAddress).symbol() returns (string memory symbol) {
                console.log("USDT symbol verified:", symbol);
            } catch {
                console.log("Failed to verify USDT symbol - address might not be a valid ERC20");
                revert("Invalid USDT address");
            }
        }
        return usdtAddress;
    }
    /**
     * @notice Deploys or retrieves the BTC price feed contract.
     * @dev If btcPriceFeed is not set, deploys a MockOracle and sets btcPriceFeed to its address.
     * @return The address of the BTC price feed (either existing or newly deployed).
     */

    function deployOrGetBTCPriceFeed() internal returns (address) {
        if (btcPriceFeed == address(0)) {
            console.log("No valid BTC_PRICE_FEED_ADDRESS provided. Deploying MockOracle for testing...");
            // Deploy MockOracle, initial value can be set as needed (e.g., 60_000 * 1e8 for BTC/USD 60000.00)
            MockOracle mockOracle = new MockOracle();
            btcPriceFeed = address(mockOracle);
            console.log("MockOracle successfully deployed at:", btcPriceFeed);
            // Verify contract code exists
            uint256 codeSize;
            address feedLocalAddress = btcPriceFeed;
            assembly {
                codeSize := extcodesize(feedLocalAddress)
            }
            console.log("Deployed BTC Price Feed code size:", codeSize);
            require(codeSize > 0, "Deployed BTC Price Feed has no code");
            // Make the contract persistent
            vm.makePersistent(btcPriceFeed);
            // Optionally, show latest answer for verification
            try mockOracle.answer() returns (int256 answer) {
                console.log("MockOracle initial price:", answer);
            } catch {
                console.log("Failed to read initial price from MockOracle.");
            }
        } else {
            console.log("Using existing BTC Price Feed at:", btcPriceFeed);
            vm.makePersistent(btcPriceFeed);
            // Optionally, verify the contract
            try MockOracle(btcPriceFeed).answer() returns (int256 answer) {
                console.log("BTC Price Feed contract verified. Current price:", answer);
            } catch {
                console.log("Failed to verify BTC Price Feed - address might not be a valid oracle");
                revert("Invalid BTC Price Feed address");
            }
        }
        return btcPriceFeed;
    }
    /**
     * @dev Converts a string to uppercase (ASCII only).
     */

    function _uppercase(string memory str) internal pure returns (string memory) {
        bytes memory bStr = bytes(str);
        for (uint256 i = 0; i < bStr.length; i++) {
            if ((uint8(bStr[i]) >= 97) && (uint8(bStr[i]) <= 122)) {
                bStr[i] = bytes1(uint8(bStr[i]) - 32);
            }
        }
        return string(bStr);
    }
}
