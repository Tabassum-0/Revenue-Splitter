// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title RevenueSplitter
/// @notice Splits any ERC-20 revenue sent to this contract among a fixed set of
///         contributors according to their ownership percentages (in basis points).
/// @dev Pull-payment design. Nobody needs to call a "deposit" function: tokens can be
///      sent with a plain `transfer`. Entitlements are computed from
///      `balanceOf(this) + totalReleased`, so this works for any number of tokens,
///      any number of deposits, and even fee-on-transfer tokens (it only accounts for
///      what actually arrived). Payees and shares are immutable after deployment.
contract RevenueSplitter is ReentrancyGuard {
    using SafeERC20 for IERC20;

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error NoPayees();
    error LengthMismatch();
    error ZeroAddress();
    error ZeroShare(address payee);
    error DuplicatePayee(address payee);
    error SharesMustSumTo100Percent(uint256 total);
    error NotAPayee(address account);
    error NothingToRelease(address account);

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event PayeeAdded(address indexed payee, uint256 shareBps);
    event PaymentReleased(IERC20 indexed token, address indexed payee, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                                 STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @notice 10_000 bps == 100%.
    uint256 public constant TOTAL_BPS = 10_000;

    address[] private _payees;

    /// @notice Ownership share of each payee in basis points.
    mapping(address payee => uint256 bps) public shares;

    /// @notice Total amount of `token` already paid out to all payees.
    mapping(IERC20 token => uint256 amount) public totalReleased;

    /// @notice Amount of `token` already paid out to a given payee.
    mapping(IERC20 token => mapping(address payee => uint256 amount)) public released;

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @param payees_ Contributor addresses (unique, non-zero).
    /// @param sharesBps_ Ownership of each contributor in basis points; must sum to 10_000.
    constructor(address[] memory payees_, uint256[] memory sharesBps_) {
        uint256 n = payees_.length;
        if (n == 0) revert NoPayees();
        if (n != sharesBps_.length) revert LengthMismatch();

        uint256 total;
        for (uint256 i; i < n; ++i) {
            address p = payees_[i];
            uint256 s = sharesBps_[i];

            if (p == address(0)) revert ZeroAddress();
            if (s == 0) revert ZeroShare(p);
            if (shares[p] != 0) revert DuplicatePayee(p);

            shares[p] = s;
            _payees.push(p);
            total += s;
            emit PayeeAdded(p, s);
        }
        if (total != TOTAL_BPS) revert SharesMustSumTo100Percent(total);
    }

    /*//////////////////////////////////////////////////////////////
                                  VIEWS
    //////////////////////////////////////////////////////////////*/

    function payeeCount() external view returns (uint256) {
        return _payees.length;
    }

    function payee(uint256 index) external view returns (address) {
        return _payees[index];
    }

    function payees() external view returns (address[] memory) {
        return _payees;
    }

    /// @notice Lifetime amount of `token` this contract has received.
    function totalReceived(IERC20 token) public view returns (uint256) {
        return token.balanceOf(address(this)) + totalReleased[token];
    }

    /// @notice Amount of `token` that `account` can claim right now.
    function pending(IERC20 token, address account) public view returns (uint256) {
        uint256 s = shares[account];
        if (s == 0) return 0;
        return (totalReceived(token) * s) / TOTAL_BPS - released[token][account];
    }

    /*//////////////////////////////////////////////////////////////
                                 RELEASE
    //////////////////////////////////////////////////////////////*/

    /// @notice Pay out `account`'s pending share of `token`. Callable by anyone;
    ///         funds always go to `account`.
    function release(IERC20 token, address account) external nonReentrant returns (uint256 amount) {
        if (shares[account] == 0) revert NotAPayee(account);
        amount = _release(token, account);
        if (amount == 0) revert NothingToRelease(account);
    }

    /// @notice Pay out every payee's pending share of `token` in one call.
    function releaseAll(IERC20 token) external nonReentrant {
        uint256 n = _payees.length;
        for (uint256 i; i < n; ++i) {
            _release(token, _payees[i]);
        }
    }

    function _release(IERC20 token, address account) private returns (uint256 amount) {
        amount = pending(token, account);
        if (amount == 0) return 0;

        // effects before interaction
        released[token][account] += amount;
        totalReleased[token] += amount;

        token.safeTransfer(account, amount);
        emit PaymentReleased(token, account, amount);
    }
}
