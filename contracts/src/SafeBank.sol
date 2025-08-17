// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC1271} from "@openzeppelin/contracts/interfaces/IERC1271.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
// EIP-712 (upgradeable variant for initializer-based clones)
import {EIP712Upgradeable} from "@openzeppelin/contracts-upgradeable/utils/cryptography/EIP712Upgradeable.sol";

contract SafeBank is Initializable, ReentrancyGuard, IERC721Receiver, IERC1271, EIP712Upgradeable {
    using SafeERC20 for IERC20;

    // ----- Timing parameters (per-vault, configurable at initialize) -----
    uint256 public withdrawalDelayInSeconds;       // e.g., 10 days
    uint256 public executionWindowInSeconds;       // e.g., 1 day
    uint256 public emergencyModeDurationInSeconds; // e.g., 2 days
    uint256 public cancelWindowLengthInSeconds;    // e.g., 1 day (guardian cancel window length)

    // Reasonable bounds (can be tuned; these are conservative)
    uint256 private constant MIN_WITHDRAWAL_DELAY = 1 days;
    uint256 private constant MAX_WITHDRAWAL_DELAY = 30 days;

    uint256 private constant MIN_EXEC_WINDOW = 1 hours;
    uint256 private constant MAX_EXEC_WINDOW = 7 days;

    uint256 private constant MIN_EMERGENCY_DURATION = 12 hours;
    uint256 private constant MAX_EMERGENCY_DURATION = 30 days;

    // Emergency wallet update (guardian proposes → owner confirms)
    uint256 public constant EMERGENCY_UPDATE_MIN_DELAY  = 2 days;
    uint256 public constant EMERGENCY_UPDATE_MAX_WINDOW = 7 days;

    // Owner recovery via ERC-1271 (guardian proposes → emergency wallet confirms)
    uint256 public constant OWNER_RECOVERY_MIN_DELAY  = 2 days;
    uint256 public constant OWNER_RECOVERY_MAX_WINDOW = 7 days;

    // Batch caps for normal withdrawal to bound gas / complexity
    uint256 public constant MAX_ERC20_ITEMS  = 50;
    uint256 public constant MAX_ERC721_ITEMS = 50;

    // ----- Roles -----
    address public owner;
    address public guardian;
    address public emergencyWallet;

    // ----- ERC20 / ERC721 structs -----
    struct ERC20Amount {
        address token;   // ERC20 token address
        uint256 amount;  // type(uint256).max => sweep-at-execution (current balance)
    }

    struct ERC721Item {
        address collection; // ERC721 contract
        uint256 tokenId;
    }

    // ----- Pending withdrawal request -----
    struct WithdrawalRequest {
        address to;
        uint256 timestamp;     // when request was submitted
        uint256 ethAmount;     // 0=no ETH, type(uint256).max=sweep
        ERC20Amount[]  erc20s; // fungible tokens
        ERC721Item[]   erc721s;// NFTs
    }

    WithdrawalRequest private _pending;
    uint256 public lastGuardianCancelTimestamp; // start of emergency mode window

    // ----- Emergency wallet update (guardian proposes → owner confirms) -----
    address private _pendingEmergencyWallet;
    uint256 public emergencyUpdateProposedAt;

    // ----- Owner recovery (guardian proposes → emergency wallet confirms by 1271) -----
    address  private _pendingNewOwner;
    uint256  public  ownerRecoveryProposedAt;
    uint256  public  ownerRecoveryNonce; // anti-replay for 1271 confirms

    // EIP-712 typed-data typehashes
    bytes32 private constant _OWNER_RECOVER_TYPEHASH = keccak256(
        "ConfirmOwnerRecovery(address vault,address newOwner,uint256 proposedAt,uint256 nonce)"
    );
    bytes32 private constant _EMERGENCY_SWEEP_TYPEHASH = keccak256(
        "EmergencySweep(address vault,uint256 cancelAt,uint256 nonce)"
    );

    // Emergency sweep nonce (anti-replay; scoped to this vault)
    uint256 public emergencySweepNonce;

    // ----- Modifiers -----
    modifier onlyOwner()    { require(msg.sender == owner, "Not owner"); _; }
    modifier onlyGuardian() { require(msg.sender == guardian, "Not guardian"); _; }

    // ----- Events -----
    event Initialized(
        address indexed owner,
        address indexed guardian,
        address indexed emergencyWallet,
        uint256 withdrawalDelayInSeconds,
        uint256 executionWindowInSeconds,
        uint256 emergencyModeDurationInSeconds,
        uint256 cancelWindowLengthInSeconds
    );

    event WithdrawalRequestedETH(address indexed to, uint256 indexed requestTimestamp, uint256 amount);
    event WithdrawalRequestedERC20(address indexed to, uint256 indexed requestTimestamp, address indexed token, uint256 amount);
    event WithdrawalRequestedERC721(address indexed to, uint256 indexed requestTimestamp, address indexed collection, uint256 tokenId);

    event WithdrawalExecutedETH(address indexed to, uint256 indexed requestTimestamp, uint256 amount);
    event WithdrawalExecutedERC20(address indexed to, uint256 indexed requestTimestamp, address indexed token, uint256 amount);
    event WithdrawalExecutedERC721(address indexed to, uint256 indexed requestTimestamp, address indexed collection, uint256 tokenId);

    event WithdrawalCancelled(address indexed by);

    // RENAMED events
    event EmergencyERC20Swept(address indexed to, address indexed token, uint256 amount);
    event EmergencyETHSwept(address indexed to, uint256 amount);
    event EmergencyERC721Swept(address indexed to, address indexed collection, uint256 tokenId);

    // Emergency wallet update
    event EmergencyWalletUpdateProposed(address indexed proposer, address indexed pendingWallet);
    event EmergencyWalletUpdated(address indexed newWallet);

    // Owner recovery
    event OwnerRecoveryProposed(address indexed proposer, address indexed newOwner, uint256 proposedAt);
    event OwnerRecovered(address indexed oldOwner, address indexed newOwner);

    // ----- Init (for minimal proxy clones) -----
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address _owner,
        address _guardian,
        address _emergencyWallet,
        uint256 _withdrawalDelayInSeconds,
        uint256 _executionWindowInSeconds,
        uint256 _emergencyModeDurationInSeconds,
        uint256 _cancelWindowLengthInSeconds
    ) external initializer {
        require(_owner != address(0), "Bad owner");
        require(_guardian != address(0), "Bad guardian");
        require(
            _emergencyWallet != address(0) &&
            _emergencyWallet != _guardian &&
            _emergencyWallet != _owner,
            "Bad emergency wallet"
        );

        // Bounds & invariants
        require(
            _withdrawalDelayInSeconds >= MIN_WITHDRAWAL_DELAY &&
            _withdrawalDelayInSeconds <= MAX_WITHDRAWAL_DELAY,
            "withdrawalDelay out of bounds"
        );
        require(
            _executionWindowInSeconds >= MIN_EXEC_WINDOW &&
            _executionWindowInSeconds <= MAX_EXEC_WINDOW,
            "executionWindow out of bounds"
        );
        require(
            _emergencyModeDurationInSeconds >= MIN_EMERGENCY_DURATION &&
            _emergencyModeDurationInSeconds <= MAX_EMERGENCY_DURATION,
            "emergencyDuration out of bounds"
        );
        // Guardian's cancel window must be >0 and cannot exceed the execution window nor the total delay.
        require(
            _cancelWindowLengthInSeconds > 0 &&
            _cancelWindowLengthInSeconds <= _executionWindowInSeconds &&
            _cancelWindowLengthInSeconds <= _withdrawalDelayInSeconds,
            "cancelWindow invalid"
        );

        owner = _owner;
        guardian = _guardian;
        emergencyWallet = _emergencyWallet;

        withdrawalDelayInSeconds       = _withdrawalDelayInSeconds;
        executionWindowInSeconds       = _executionWindowInSeconds;
        emergencyModeDurationInSeconds = _emergencyModeDurationInSeconds;
        cancelWindowLengthInSeconds    = _cancelWindowLengthInSeconds;

        // Initialize EIP-712 domain (name, version).
        __EIP712_init("SafeBank", "1");

        emit Initialized(
            _owner,
            _guardian,
            _emergencyWallet,
            withdrawalDelayInSeconds,
            executionWindowInSeconds,
            emergencyModeDurationInSeconds,
            cancelWindowLengthInSeconds
        );
    }

    // =========================
    // Withdrawal flow (ETH + ERC20 + ERC721)
    // =========================

    function submitWithdrawalRequest(
        address to,
        uint256 ethAmount,                 // 0=no ETH; max=sweep at execution
        ERC20Amount[]  calldata erc20s,
        ERC721Item[]   calldata erc721s
    ) external onlyOwner {
        // No withdrawal requests allowed during emergency mode
        require(!emergencyExitModeActive(), "In emergency: use sweep");

        // If prior request expired, auto-clear; else reject to avoid overlap
        if (_pending.timestamp != 0) {
            if (block.timestamp > _pending.timestamp + withdrawalDelayInSeconds + executionWindowInSeconds) {
                delete _pending; // deleting a struct with dynamic arrays zeroes storage pointers
            } else {
                revert("Request exists");
            }
        }

        _isValidInput(to, ethAmount, erc20s, erc721s);

        _pending.to = to;
        uint256 reqTs = block.timestamp;
        _pending.timestamp = reqTs;
        _pending.ethAmount = ethAmount;

        if (ethAmount > 0) {
            emit WithdrawalRequestedETH(to, reqTs, ethAmount);
        }

        for (uint256 i = 0; i < erc20s.length; i++) {
            _pending.erc20s.push(erc20s[i]);
            emit WithdrawalRequestedERC20(to, reqTs, erc20s[i].token, erc20s[i].amount);
        }
        for (uint256 j = 0; j < erc721s.length; j++) {
            _pending.erc721s.push(erc721s[j]);
            emit WithdrawalRequestedERC721(to, reqTs, erc721s[j].collection, erc721s[j].tokenId);
        }
    }

    function executeWithdrawal() external onlyOwner nonReentrant {
        uint256 ts = _pending.timestamp;
        require(ts != 0, "No request");

        uint256 start = ts + withdrawalDelayInSeconds;
        require(block.timestamp >= start, "Too early");
        require(block.timestamp <= start + executionWindowInSeconds, "Window expired");

        address to = _pending.to;

        uint256 ethAmt = _pending.ethAmount;
        uint256 fLen  = _pending.erc20s.length;
        uint256 nLen  = _pending.erc721s.length;

        // Copy to memory, then clear storage before external calls
        ERC20Amount[]  memory tks = new ERC20Amount[](fLen);
        ERC721Item[]   memory nfs = new ERC721Item[](nLen);
        for (uint256 i = 0; i < fLen; i++)  tks[i] = _pending.erc20s[i];
        for (uint256 j = 0; j < nLen; j++)  nfs[j] = _pending.erc721s[j];
        delete _pending;

        // ETH
        if (ethAmt > 0) {
            uint256 payout = ethAmt == type(uint256).max ? address(this).balance : ethAmt;
            (bool ok, ) = to.call{value: payout}("");
            require(ok, "ETH transfer failed");
            emit WithdrawalExecutedETH(to, ts, payout);
        }

        // ERC20s
        for (uint256 i2 = 0; i2 < fLen; i2++) {
            address token = tks[i2].token;
            uint256 amt   = tks[i2].amount;

            uint256 payout = (amt == type(uint256).max)
                ? IERC20(token).balanceOf(address(this))
                : amt;

            IERC20(token).safeTransfer(to, payout);
            emit WithdrawalExecutedERC20(to, ts, token, payout);
        }

        // ERC721s — transfer only if still owned by this vault
        for (uint256 j2 = 0; j2 < nLen; j2++) {
            address col = nfs[j2].collection;
            uint256 id  = nfs[j2].tokenId;

            if (IERC721(col).ownerOf(id) == address(this)) {
                IERC721(col).safeTransferFrom(address(this), to, id);
                emit WithdrawalExecutedERC721(to, ts, col, id);
            }
        }
    }

    // Guardian late cancel → enters emergency mode
    function cancelWithdrawalByGuardian() external onlyGuardian {
        require(guardianCanCancel(), "Cannot cancel now");
        uint256 ts = _pending.timestamp;
        require(ts != 0, "No request");

        uint256 cancelWindowStart = ts + withdrawalDelayInSeconds - cancelWindowLengthInSeconds;
        uint256 executeStart      = ts + withdrawalDelayInSeconds;

        require(block.timestamp >= cancelWindowStart, "Too early");
        require(block.timestamp <  executeStart,      "Too late");

        delete _pending;
        lastGuardianCancelTimestamp = block.timestamp; // start emergency window
        emit WithdrawalCancelled(msg.sender);
    }

    // ===================
    // Emergency exit sweep
    // ===================

    /// @notice During emergency mode, either:
    ///         - the owner calls directly (no signature), OR
    ///         - anyone calls with a valid ERC-1271 signature from the current emergencyWallet
    ///           authorizing a sweep for THIS emergency window (bound to lastGuardianCancelTimestamp).
    function emergencyExitSweep(
        bool sweepETH,                      // if true, send all ETH balance to emergencyWallet
        address[] calldata erc20Tokens,     // ERC20 tokens to sweep (full balances)
        address[] calldata collections,     // ERC721 collections
        uint256[][] calldata tokenIds,      // per-collection token IDs
        bytes calldata sigFromEmergency     // empty if msg.sender == owner; else 1271 signature from emergencyWallet
    ) external nonReentrant {
        require(emergencyExitModeActive(), "Not in emergency");

        if (msg.sender != owner) {
            // Validate 1271 signature from emergencyWallet over current emergency window
                        bytes32 digest = _hashTypedDataV4(keccak256(abi.encode(
                _EMERGENCY_SWEEP_TYPEHASH,
                address(this),
                lastGuardianCancelTimestamp,
                emergencySweepNonce
            )));

            bytes4 magic;
            try IERC1271(emergencyWallet).isValidSignature(digest, sigFromEmergency) returns (bytes4 m) {
                magic = m;
            } catch {
                revert("Emergency wallet must support IERC1271");
            }
            require(magic == 0x1626ba7e, "Invalid emergency 1271 signature");

            // anti-replay for this window
            emergencySweepNonce++;
        }

        // ETH
        if (sweepETH) {
            uint256 amt = address(this).balance;
            (bool ok, ) = emergencyWallet.call{value: amt}("");
            require(ok, "ETH transfer failed");
            emit EmergencyETHSwept(emergencyWallet, amt);
        }

        // ERC20s
        for (uint256 i = 0; i < erc20Tokens.length; i++) {
            address t = erc20Tokens[i];
            require(t != address(0), "Zero token");
            uint256 amt = IERC20(t).balanceOf(address(this));
            IERC20(t).safeTransfer(emergencyWallet, amt);
            emit EmergencyERC20Swept(emergencyWallet, t, amt);
        }

        // NFTs
        require(collections.length == tokenIds.length, "bad NFT array lens");
        for (uint256 j = 0; j < collections.length; j++) {
            address col = collections[j];
            require(col != address(0), "Zero collection");
            uint256[] calldata ids = tokenIds[j];
            for (uint256 k = 0; k < ids.length; k++) {
                uint256 id = ids[k];
                if (IERC721(col).ownerOf(id) == address(this)) {
                    IERC721(col).safeTransferFrom(address(this), emergencyWallet, id);
                    emit EmergencyERC721Swept(emergencyWallet, col, id);
                }
            }
        }
    }

    // ===========================================
    // Emergency wallet update (guardian → owner)
    // ===========================================

    function proposeEmergencyWallet(address newWallet) external onlyGuardian {
        require(!emergencyExitModeActive(), "No update during emergency");
        require(newWallet != address(0), "Zero wallet");
        require(newWallet != owner && newWallet != guardian && newWallet != address(this), "Forbidden wallet");

        _pendingEmergencyWallet = newWallet;
        emergencyUpdateProposedAt = block.timestamp;
        emit EmergencyWalletUpdateProposed(msg.sender, newWallet);
    }

    function confirmEmergencyWallet() external onlyOwner {
        address pending = _pendingEmergencyWallet;
        require(pending != address(0), "No proposal");
        uint256 t = emergencyUpdateProposedAt;
        require(block.timestamp >= t + EMERGENCY_UPDATE_MIN_DELAY, "Too early");
        require(block.timestamp <= t + EMERGENCY_UPDATE_MIN_DELAY + EMERGENCY_UPDATE_MAX_WINDOW, "Too late");

        emergencyWallet = pending;
        delete _pendingEmergencyWallet;
        delete emergencyUpdateProposedAt;
        emit EmergencyWalletUpdated(emergencyWallet);
    }

    // ================================================
    // Owner recovery (guardian → emergency wallet 1271)
    // ================================================

    function proposeOwnerRecovery(address newOwner_) external onlyGuardian {
        // Allowed during emergency mode (restores liveness if owner key is lost)
        require(newOwner_ != address(0) && newOwner_ != guardian && newOwner_ != address(this), "Bad new owner");
        _pendingNewOwner = newOwner_;
        ownerRecoveryProposedAt = block.timestamp;
        emit OwnerRecoveryProposed(msg.sender, newOwner_, ownerRecoveryProposedAt);
    }

    /// @notice Confirm owner recovery with a signature validated by the CURRENT emergencyWallet via ERC-1271.
    ///         The signed typed-data binds (vault, newOwner, proposedAt, nonce) under this contract's EIP-712 domain.
    function confirmOwnerRecoveryWithSig(bytes calldata sig) external {
        address pending = _pendingNewOwner;
        require(pending != address(0), "No pending recovery");

        uint256 t = ownerRecoveryProposedAt;
        require(block.timestamp >= t + OWNER_RECOVERY_MIN_DELAY, "Too early");
        require(block.timestamp <= t + OWNER_RECOVERY_MIN_DELAY + OWNER_RECOVERY_MAX_WINDOW, "Too late");

        bytes32 digest = _hashTypedDataV4(keccak256(abi.encode(
            _OWNER_RECOVER_TYPEHASH,
            address(this),
            pending,
            t,
            ownerRecoveryNonce
        )));

        bytes4 magic;
        try IERC1271(emergencyWallet).isValidSignature(digest, sig) returns (bytes4 m) {
            magic = m;
        } catch {
            revert("Emergency wallet must support IERC1271");
        }
        require(magic == 0x1626ba7e, "Invalid emergency 1271 signature");

        ownerRecoveryNonce++; // anti-replay

        address old = owner;
        owner = pending;
        delete _pendingNewOwner;
        delete ownerRecoveryProposedAt;

        emit OwnerRecovered(old, owner);
    }

    // ===== Views =====

    function emergencyExitModeActive() public view returns (bool) {
        uint256 t = lastGuardianCancelTimestamp;
        return t != 0 && block.timestamp < t + emergencyModeDurationInSeconds;
    }

    function guardianCanCancel() public view returns (bool) {
        return !emergencyExitModeActive();
    }

    function hasActiveRequest() public view returns (bool) {
        uint256 ts = _pending.timestamp;
        if (ts == 0) return false;
        return block.timestamp <= ts + withdrawalDelayInSeconds + executionWindowInSeconds;
    }

    function getPendingRequest()
        external
        view
        returns (
            address to,
            uint256 timestamp,
            uint256 unlockAt,
            uint256 windowEnd,
            uint256 ethAmount,
            ERC20Amount[] memory erc20s,
            ERC721Item[]  memory erc721s
        )
    {
        to        = _pending.to;
        timestamp = _pending.timestamp;
        ethAmount = _pending.ethAmount;

        if (
    timestamp == 0 || 
    block.timestamp > timestamp + withdrawalDelayInSeconds + executionWindowInSeconds
) 
 {
            return (to, 0, 0, 0, 0, new ERC20Amount[](0), new ERC721Item[](0));
        }

        unlockAt  = timestamp + withdrawalDelayInSeconds;
        windowEnd = unlockAt + executionWindowInSeconds;

        uint256 fLen = _pending.erc20s.length;
        uint256 nLen = _pending.erc721s.length;

        erc20s  = new ERC20Amount[](fLen);
        erc721s = new ERC721Item[](nLen);

        for (uint256 i = 0; i < fLen; i++) erc20s[i] = _pending.erc20s[i];
        for (uint256 j = 0; j < nLen; j++) erc721s[j] = _pending.erc721s[j];
    }

    // ========================
    // ERC-721 / ETH receiving
    // ========================

    receive() external payable {}

    function onERC721Received(address, address, uint256, bytes calldata)
        external
        pure
        override
        returns (bytes4)
    {
        return IERC721Receiver.onERC721Received.selector;
    }

    // ==========================
    // IERC-1271 (for SafeBank-as-emergency wallet)
    // ==========================

    /// @notice Validate a signature according to this vault's owner model.
    /// If owner is an EOA, accept ECDSA from that EOA.
    /// If owner is a contract, delegate to its ERC-1271.
    function isValidSignature(bytes32 hash, bytes calldata signature)
        external
        view
        override
        returns (bytes4)
    {
        address o = owner;
        if (o.code.length == 0) {
            (address rec, ECDSA.RecoverError err, ) = ECDSA.tryRecover(hash, signature);
            if (err == ECDSA.RecoverError.NoError && rec == o) {
                return 0x1626ba7e; // ERC-1271 magic value
            }
            return 0xffffffff;
        } else {
            // Delegate validation to owner's 1271
            try IERC1271(o).isValidSignature(hash, signature) returns (bytes4 magic) {
                return (magic == bytes4(0x1626ba7e)) ? bytes4(0x1626ba7e) : bytes4(0xffffffff);
            } catch {
                return bytes4(0xffffffff);
            }
        }
    }

    // ==========================
    // Internal input validation
    // ==========================

    function _isValidInput(
        address to,
        uint256 ethAmount,
        ERC20Amount[]  calldata erc20s,
        ERC721Item[]   calldata erc721s
    ) private view {
        require(to != address(0) && to != address(this), "Invalid recipient");
        require(erc20s.length <= MAX_ERC20_ITEMS,  "Too many ERC20 items");
        require(erc721s.length <= MAX_ERC721_ITEMS, "Too many ERC721 items");
        require(ethAmount > 0 || erc20s.length > 0 || erc721s.length > 0, "No items");

        // ETH validation
        if (ethAmount != 0 && ethAmount != type(uint256).max) {
            require(address(this).balance >= ethAmount, "Insufficient ETH");
        }

        // ERC20 validation
        for (uint256 i = 0; i < erc20s.length; i++) {
            address token = erc20s[i].token;
            uint256 amt   = erc20s[i].amount;
            require(token != address(0), "Invalid ERC20 token");
            require(amt > 0, "ERC20 amount == 0");
            // NOTE: For rebasing/fee tokens, balances may drift by execution time; execute may revert on shortfall.
            if (amt != type(uint256).max) {
                require(IERC20(token).balanceOf(address(this)) >= amt, "Insufficient token");
            }
        }

        // ERC721 validation (must be owned at request time)
        for (uint256 j = 0; j < erc721s.length; j++) {
            address col = erc721s[j].collection;
            uint256 id  = erc721s[j].tokenId;
            require(col != address(0), "Invalid ERC721 collection");
            require(IERC721(col).ownerOf(id) == address(this), "Vault not owner of NFT");
        }
    }
}
