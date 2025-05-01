// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../test/mocks/MockUSDT.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title BaseDeployScript
 * @notice Provides shared deployment logic and variables for pool deployment scripts.
 */
abstract contract BaseDeployScript is Script {
    // Shared deployment parameters
    string public clientChainRPC;
    uint256 public clientChain;
    uint256 public deployerPrivateKey;
    address public deployer;
    address public owner;

    address public usdtAddress;

    /**
     * @notice Reads environment variables and sets up common deployment parameters.
     *         Deploys MockUSDT if USDT_ADDRESS is not provided.
     */
    function setUp() public virtual {
        // Read RPC endpoint and create/select fork for testing
        clientChainRPC = vm.envString("TESTNET_RPC");
        clientChain = vm.createSelectFork(clientChainRPC);

        // Read deployer and owner private keys from environment
        deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        deployer = vm.addr(deployerPrivateKey);

        // Optionally, support separate owner account
        uint256 ownerPrivateKey = vm.envOr("OWNER_PRIVATE_KEY", deployerPrivateKey);
        owner = vm.addr(ownerPrivateKey);

        // Read or deploy MockUSDT contract
        usdtAddress = vm.envOr("USDT_ADDRESS", address(0));
        if (usdtAddress == address(0)) {
            console.log("No USDT_ADDRESS provided. Deploying MockUSDT for testing...");
            MockUSDT mockUsdt = new MockUSDT("Mock USDT", "USDT", 6);
            usdtAddress = address(mockUsdt);
            // Mint test tokens to deployer and owner
            mockUsdt.mint(deployer, 1_000_000 * 1e6);
            if (owner != deployer) {
                mockUsdt.mint(owner, 1_000_000 * 1e6);
            }
            console.log("MockUSDT deployed at:", usdtAddress);
        }
    }
}
