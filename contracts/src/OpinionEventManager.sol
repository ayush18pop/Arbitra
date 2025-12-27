// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./IArbitraCore.sol";
import "./ReputationManager.sol";

/**
 * @title OpinionEventManager
 * @notice Core contract for creating events and submitting stake-backed opinions
 */
contract OpinionEventManager is ReentrancyGuard, IArbitraCore {
    using SafeERC20 for IERC20;
    
    // ============ Constants ============
    
    IERC20 public immutable mneeToken;
    ReputationManager public immutable reputationManager;
    
    uint256 public constant MIN_EVENT_DURATION = 1 hours;
    uint256 public constant MAX_EVENT_DURATION = 30 days;
    uint256 public constant PLATFORM_FEE_BPS = 100;  // 1%
    
    // ============ State ============
    
    mapping(bytes32 => OpinionEvent) public events;
    mapping(bytes32 => mapping(address => Opinion)) public opinions;
    mapping(bytes32 => mapping(uint8 => uint256)) public optionStakes;  // eventId => option => totalStake
    mapping(bytes32 => address[]) public eventParticipants;
    
    bytes32[] public allEventIds;
    address public settlementEngine;
    address public feeCollector;
    
    // ============ Constructor ============
    
    constructor(
        address _mneeToken,
        address _reputationManager,
        address _feeCollector
    ) {
        mneeToken = IERC20(_mneeToken);
        reputationManager = ReputationManager(_reputationManager);
        feeCollector = _feeCollector;
    }
    
    // ============ External Functions ============
    
    function createEvent(
        bytes32 _metadataHash,
        uint256 _submissionDuration,
        uint256 _resolutionBuffer,
        uint256 _minStake,
        uint256 _maxStake,
        uint8 _numOptions
    ) external returns (bytes32 eventId) {
        require(_submissionDuration >= MIN_EVENT_DURATION, "Duration too short");
        require(_submissionDuration <= MAX_EVENT_DURATION, "Duration too long");
        require(_numOptions >= 2 && _numOptions <= 10, "Invalid option count");
        require(_minStake > 0 && _maxStake >= _minStake, "Invalid stake bounds");
        
        eventId = keccak256(abi.encodePacked(
            msg.sender,
            _metadataHash,
            block.timestamp,
            block.number
        ));
        
        require(events[eventId].createdAt == 0, "Event already exists");
        
        events[eventId] = OpinionEvent({
            eventId: eventId,
            metadataHash:  _metadataHash,
            creator: msg.sender,
            createdAt: block.timestamp,
            submissionDeadline:  block.timestamp + _submissionDuration,
            resolutionDeadline: block.timestamp + _submissionDuration + _resolutionBuffer,
            minStake:  _minStake,
            maxStake: _maxStake,
            numOptions: _numOptions,
            state: EventState. Active,
            resolvedOutcome:  0,
            totalStaked: 0
        });
        
        allEventIds.push(eventId);
        
        emit EventCreated(
            eventId,
            msg. sender,
            events[eventId].submissionDeadline,
            events[eventId].resolutionDeadline
        );
        
        return eventId;
    }
    
    function submitOpinion(
        bytes32 _eventId,
        uint8 _selectedOption,
        uint256 _stakeAmount
    ) external nonReentrant {
        OpinionEvent storage evt = events[_eventId];
        
        require(evt.state == EventState.Active, "Event not active");
        require(block.timestamp < evt.submissionDeadline, "Submission closed");
        require(_selectedOption < evt.numOptions, "Invalid option");
        require(_stakeAmount >= evt.minStake && _stakeAmount <= evt.maxStake, "Invalid stake");
        require(opinions[_eventId][msg.sender].stakeAmount == 0, "Already submitted");
        
        // Transfer MNEE stake
        mneeToken.safeTransferFrom(msg.sender, address(this), _stakeAmount);
        
        // Calculate weighted influence
        uint256 weightedInfluence = reputationManager.getWeightedInfluence(
            msg.sender,
            _stakeAmount
        );
        
        opinions[_eventId][msg.sender] = Opinion({
            participant: msg.sender,
            selectedOption: _selectedOption,
            stakeAmount: _stakeAmount,
            weightedInfluence: weightedInfluence,
            submittedAt: block.timestamp,
            settled: false
        });
        
        optionStakes[_eventId][_selectedOption] += _stakeAmount;
        evt.totalStaked += _stakeAmount;
        eventParticipants[_eventId].push(msg.sender);
        
        emit OpinionSubmitted(
            _eventId,
            msg.sender,
            _selectedOption,
            _stakeAmount,
            weightedInfluence
        );
    }
    
    function getEventParticipants(bytes32 _eventId) external view returns (address[] memory) {
        return eventParticipants[_eventId];
    }
    
    function getOpinion(bytes32 _eventId, address _participant) external view returns (Opinion memory) {
        return opinions[_eventId][_participant];
    }
}