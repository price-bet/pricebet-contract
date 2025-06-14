// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract MockOracle is AggregatorV3Interface {
    uint8 private _decimals;
    string private _description;
    uint256 private _version;

    uint80 public roundId;
    int256 public answer;
    uint256 public startedAt;
    uint256 public updatedAt;
    uint80 public answeredInRound;

    constructor() {
        _decimals = 8;
        _description = "Mock Oracle";
        _version = 1;
        roundId = 1;
        answer = 50000e8; // Default price
        startedAt = block.timestamp;
        updatedAt = block.timestamp;
        answeredInRound = roundId;
    }

    // Set all fields for a round, for advanced testing
    function setRoundData(
        uint80 _roundId,
        int256 _answer,
        uint256 _startedAt,
        uint256 _updatedAt,
        uint80 _answeredInRound
    ) external {
        require(_startedAt <= block.timestamp, "startedAt in future");
        require(_updatedAt <= block.timestamp, "updatedAt in future");
        require(_startedAt <= _updatedAt, "startedAt after updatedAt");

        roundId = _roundId;

        answer = _answer;
        startedAt = _startedAt;

        updatedAt = _updatedAt;
        answeredInRound = _answeredInRound;
    }

    // Only update the price and timestamp
    function setAnswer(int256 _answer) external {
        answer = _answer;
        updatedAt = block.timestamp;
    }

    function decimals() external view override returns (uint8) {
        return _decimals;
    }

    function description() external view override returns (string memory) {
        return _description;
    }

    function version() external view override returns (uint256) {
        return _version;
    }

    function getRoundData(uint80 /* _roundId */ )
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (roundId, answer, startedAt, updatedAt, answeredInRound);
    }

    function latestRoundData() external view override returns (uint80, int256, uint256, uint256, uint80) {
        return (roundId, answer, startedAt, updatedAt, answeredInRound);
    }

    function latestAnswer() external view returns (int256) {
        return answer;
    }
}
