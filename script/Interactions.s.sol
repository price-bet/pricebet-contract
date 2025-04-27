// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract SetRoundResultScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address poolAddress = vm.envAddress("POOL_ADDRESS");
        uint256 roundId = vm.envUint("ROUND_ID");
        uint256 resultPrice = vm.envUint("RESULT_PRICE");

        BitcoinPricePredictionPool pool = BitcoinPricePredictionPool(poolAddress);

        vm.startBroadcast(deployerPrivateKey);
        pool.setRoundResult(roundId, resultPrice);
        vm.stopBroadcast();

        console.log("Round result set for round:", roundId);
        console.log("Result price:", resultPrice);
    }
}

contract ReplenishPoolScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address poolAddress = vm.envAddress("POOL_ADDRESS");
        address usdtAddress = vm.envAddress("USDT_ADDRESS");
        uint256 amount = vm.envUint("AMOUNT");

        BitcoinPricePredictionPool pool = BitcoinPricePredictionPool(poolAddress);
        IERC20 usdt = IERC20(usdtAddress);

        vm.startBroadcast(deployerPrivateKey);
        usdt.approve(poolAddress, amount);
        pool.replenishPool(amount);
        vm.stopBroadcast();

        console.log("Pool replenished with amount:", amount);
        console.log("New pool balance:", pool.poolBalance());
    }
}

contract StartNewRoundScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address poolAddress = vm.envAddress("POOL_ADDRESS");

        BitcoinPricePredictionPool pool = BitcoinPricePredictionPool(poolAddress);

        vm.startBroadcast(deployerPrivateKey);
        pool.startNewRound();
        vm.stopBroadcast();

        console.log("New round started with ID:", pool.currentRoundId());
    }
}
