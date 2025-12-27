// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./IArbitraCore.sol";
import "./OpinionEventManager.sol";
import "./ReputationManager.sol";

/**
 * @title SettlementEngine
 * @notice Handles outcome resolution and stake redistribution
 */
contract SettlementEngine is ReentrancyGuard, IArbitraCore {
    using SafeERC20 for IERC20;
    
    // ============ Constants ============
    
    uint256 public constant SLASH_RATE_BPS = 5000;    // 50% slash for incorrect
    uint256 public constant REWARD_RATE_BPS = 8000;   // 80% of slashed pool to correct
    uint256 public constant PLATFORM_SHARE_BPS = 2000; // 20% to platform
    
    // ============ State ============
    
    IERC20 public immutable mneeToken;
    OpinionEventManager public immutable eventManager;
    ReputationManager public immutable reputationManager;
    
    mapping(address => bool) public authorizedResolvers;
    mapping(bytes32 => bool) public eventSettled;
    
    address public feeCollector;
    
    // ============ Constructor ============
    
    constructor(
        address _mneeToken,
        address _eventManager,
        address _reputationManager,
        address _feeCollector
    ) {
        mneeToken = IERC20(_mneeToken);
        eventManager = OpinionEventManager(_eventManager);
        reputationManager = ReputationManager(_reputationManager);
        feeCollector = _feeCollector;
    }
    
    // ============ External Functions ============
    
    function resolveAndSettle(
        bytes32 _eventId,
        uint8 _outcome,
        bytes calldata _proofData
    ) external nonReentrant {
        require(authorizedResolvers[msg.sender], "Not authorized resolver");
        require(!eventSettled[_eventId], "Already settled");
        
        // Get event data
        (
            ,,,,,
            uint256 resolutionDeadline,
            ,,
            IArbitraCore.EventState state,
            ,
            uint256 totalStaked
        ) = eventManager.events(_eventId);
        
        require(state == EventState.Active || state == EventState.AwaitingResolution, "Invalid state");
        require(block.timestamp >= resolutionDeadline, "Too early to resolve");
        
        // Calculate pools
        address[] memory participants = eventManager.getEventParticipants(_eventId);
        
        uint256 correctPool = 0;
        uint256 incorrectPool = 0;
        
        for (uint256 i = 0; i < participants. length; i++) {
            IArbitraCore.Opinion memory opinion = eventManager.getOpinion(_eventId, participants[i]);
            
            if (opinion.selectedOption == _outcome) {
                correctPool += opinion.stakeAmount;
            } else {
                incorrectPool += opinion.stakeAmount;
            }
        }
        
        // Calculate slashed amount
        uint256 slashedAmount = (incorrectPool * SLASH_RATE_BPS) / 10000;
        uint256 rewardPool = (slashedAmount * REWARD_RATE_BPS) / 10000;
        uint256 platformFee = slashedAmount - rewardPool;
        
        // Settle each participant
        for (uint256 i = 0; i < participants.length; i++) {
            _settleParticipant(
                _eventId,
                participants[i],
                _outcome,
                correctPool,
                rewardPool
            );
        }
        
        // Transfer platform fee
        if (platformFee > 0) {
            mneeToken.safeTransfer(feeCollector, platformFee);
        }
        
        eventSettled[_eventId] = true;
        
        emit EventResolved(_eventId, _outcome, correctPool, slashedAmount);
    }
    
    // ============ Internal Functions ============
    
    function _settleParticipant(
        bytes32 _eventId,
        address _participant,
        uint8 _outcome,
        uint256 _correctPool,
        uint256 _rewardPool
    ) internal {
        IArbitraCore.Opinion memory opinion = eventManager.getOpinion(_eventId, _participant);
        
        uint256 payout;
        int256 reputationDelta;
        
        if (opinion. selectedOption == _outcome) {
            // Correct:  return stake + proportional reward
            uint256 reward = (_rewardPool * opinion.stakeAmount) / _correctPool;
            payout = opinion.stakeAmount + reward;
            reputationDelta = int256((opinion.weightedInfluence * 10) / 100); // +10% influence
        } else {
            // Incorrect: return stake minus slash
            uint256 slashed = (opinion.stakeAmount * SLASH_RATE_BPS) / 10000;
            payout = opinion.stakeAmount - slashed;
            reputationDelta = -int256((opinion.weightedInfluence * 5) / 100); // -5% influence
        }
        
        // Transfer payout
        if (payout > 0) {
            mneeToken.safeTransfer(_participant, payout);
        }
        
        emit SettlementExecuted(_eventId, _participant, payout, reputationDelta);
    }
}