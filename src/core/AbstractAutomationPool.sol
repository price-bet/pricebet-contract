// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CommonStorage} from "../storage/CommonStorage.sol";

/// @title AbstractAutomationPool
/// @notice Abstract base contract for automation logic reuse in different pools.
abstract contract AbstractAutomationPool is CommonStorage {
    // Internal functions to be implemented by child contracts for business logic
    function _lockRound(uint256 roundId) internal virtual;
    function _revealAndSettle(uint256 roundId) internal virtual;
    function _startNewRound() internal virtual;
}
