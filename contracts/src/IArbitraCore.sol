// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface IArbitraCore {
    // ============ Structs ============
    
    struct OpinionEvent {
        bytes32 eventId;
        bytes32 metadataHash;        // IPFS hash of full event description
        address creator;
        uint256 createdAt;
        uint256 submissionDeadline;
        uint256 resolutionDeadline;
        uint256 minStake;
        uint256 maxStake;
        uint8 numOptions;
        EventState state;
        uint8 resolvedOutcome;
        uint256 totalStaked;
    }
    
    struct Opinion {
        address participant;
        uint8 selectedOption;
        uint256 stakeAmount;
        uint256 weightedInfluence;   // stake × reputation at submission time
        uint256 submittedAt;
        bool settled;
    }
    
    struct Participant {
        uint256 reputationScore;     // Scaled by 1e18 for precision
        uint256 totalEventsParticipated;
        uint256 correctPredictions;
        uint256 lastUpdateBlock;
        bool exists;
    }
    
    enum EventState {
        Created,
        Active,
        AwaitingResolution,
        Resolved,
        Cancelled
    }
    
    // ============ Events ============
    
    event EventCreated(
        bytes32 indexed eventId,
        address indexed creator,
        uint256 submissionDeadline,
        uint256 resolutionDeadline
    );
    
    event OpinionSubmitted(
        bytes32 indexed eventId,
        address indexed participant,
        uint8 selectedOption,
        uint256 stakeAmount,
        uint256 weightedInfluence
    );
    
    event EventResolved(
        bytes32 indexed eventId,
        uint8 outcome,
        uint256 totalCorrectStake,
        uint256 slashedPool
    );
    
    event SettlementExecuted(
        bytes32 indexed eventId,
        address indexed participant,
        uint256 payout,
        int256 reputationDelta
    );
    
    event ReputationUpdated(
        address indexed participant,
        uint256 oldScore,
        uint256 newScore
    );
}