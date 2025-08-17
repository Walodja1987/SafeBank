// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

interface ISafeBank {
    function initialize(
        address _owner,
        address _guardian,
        address _emergencyWallet,
        uint256 _withdrawalDelayInSeconds,
        uint256 _executionWindowInSeconds,
        uint256 _emergencyModeDurationInSeconds,
        uint256 _cancelWindowLengthInSeconds
    ) external;
}

contract SafeBankFactory {
    using Clones for address;

    address public immutable implementation;

    // Preset defaults (current recommended values)
    uint256 public constant DEFAULT_WITHDRAWAL_DELAY_IN_SECONDS        = 10 days;
    uint256 public constant DEFAULT_EXECUTION_WINDOW_IN_SECONDS        = 1 days;
    uint256 public constant DEFAULT_EMERGENCY_MODE_DURATION_IN_SECONDS = 2 days;
    uint256 public constant DEFAULT_CANCEL_WINDOW_LENGTH_IN_SECONDS    = 1 days;

    event SafeBankDeployed(
        address indexed vault,
        address indexed owner,
        address indexed guardian,
        address emergencyWallet,
        uint256 withdrawalDelayInSeconds,
        uint256 executionWindowInSeconds,
        uint256 emergencyModeDurationInSeconds,
        uint256 cancelWindowLengthInSeconds
    );

    event SafeBankDeployedDeterministic(
        address indexed vault,
        bytes32 salt,
        address indexed owner,
        address indexed guardian,
        address emergencyWallet,
        uint256 withdrawalDelayInSeconds,
        uint256 executionWindowInSeconds,
        uint256 emergencyModeDurationInSeconds,
        uint256 cancelWindowLengthInSeconds
    );

    constructor(address _implementation) {
        require(_implementation != address(0), "impl=0");
        implementation = _implementation;
    }

    /// @notice Deploy with custom timings (CREATE).
    function createSafeBankCustom(
        address _owner,
        address _guardian,
        address _emergencyWallet,
        uint256 _withdrawalDelayInSeconds,
        uint256 _executionWindowInSeconds,
        uint256 _emergencyModeDurationInSeconds,
        uint256 _cancelWindowLengthInSeconds
    ) public returns (address vault) {
        vault = implementation.clone();
        ISafeBank(vault).initialize(
            _owner,
            _guardian,
            _emergencyWallet,
            _withdrawalDelayInSeconds,
            _executionWindowInSeconds,
            _emergencyModeDurationInSeconds,
            _cancelWindowLengthInSeconds
        );
        emit SafeBankDeployed(
            vault,
            _owner,
            _guardian,
            _emergencyWallet,
            _withdrawalDelayInSeconds,
            _executionWindowInSeconds,
            _emergencyModeDurationInSeconds,
            _cancelWindowLengthInSeconds
        );
    }

    /// @notice Deploy with preset defaults (10d / 1d / 2d / 1d).
    function createSafeBank(
        address _owner,
        address _guardian,
        address _emergencyWallet
    ) external returns (address vault) {
        return createSafeBankCustom(
            _owner,
            _guardian,
            _emergencyWallet,
            DEFAULT_WITHDRAWAL_DELAY_IN_SECONDS,
            DEFAULT_EXECUTION_WINDOW_IN_SECONDS,
            DEFAULT_EMERGENCY_MODE_DURATION_IN_SECONDS,
            DEFAULT_CANCEL_WINDOW_LENGTH_IN_SECONDS
        );
    }

    /// @notice Deterministic deployment with custom timings (CREATE2).
    function createSafeBankDeterministicCustom(
        bytes32 salt,
        address _owner,
        address _guardian,
        address _emergencyWallet,
        uint256 _withdrawalDelayInSeconds,
        uint256 _executionWindowInSeconds,
        uint256 _emergencyModeDurationInSeconds,
        uint256 _cancelWindowLengthInSeconds
    ) public returns (address vault) {
        vault = implementation.cloneDeterministic(salt);
        ISafeBank(vault).initialize(
            _owner,
            _guardian,
            _emergencyWallet,
            _withdrawalDelayInSeconds,
            _executionWindowInSeconds,
            _emergencyModeDurationInSeconds,
            _cancelWindowLengthInSeconds
        );
        emit SafeBankDeployedDeterministic(
            vault,
            salt,
            _owner,
            _guardian,
            _emergencyWallet,
            _withdrawalDelayInSeconds,
            _executionWindowInSeconds,
            _emergencyModeDurationInSeconds,
            _cancelWindowLengthInSeconds
        );
    }

    /// @notice Deterministic deployment with preset defaults.
    function createSafeBankDeterministic(
        bytes32 salt,
        address _owner,
        address _guardian,
        address _emergencyWallet
    ) external returns (address vault) {
        return createSafeBankDeterministicCustom(
            salt,
            _owner,
            _guardian,
            _emergencyWallet,
            DEFAULT_WITHDRAWAL_DELAY_IN_SECONDS,
            DEFAULT_EXECUTION_WINDOW_IN_SECONDS,
            DEFAULT_EMERGENCY_MODE_DURATION_IN_SECONDS,
            DEFAULT_CANCEL_WINDOW_LENGTH_IN_SECONDS
        );
    }

    /// @notice Compute the address for a deterministic clone (without deploying).
    function predictDeterministicAddress(bytes32 salt) external view returns (address predicted) {
        predicted = implementation.predictDeterministicAddress(salt, address(this));
    }
}
