// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "./IArbitraCore.sol";

/**
 * @title ReputationManager
 * @notice Stores and manages EigenTrust-derived reputation scores
 * @dev Reputation is non-transferable and updates are monotonic in time
 */
abstract contract ReputationManager is Ownable, Pausable, IArbitraCore {
    
    // ============ Constants ============
    
    uint256 public constant INITIAL_REPUTATION = 100 * 1e18;  // Base score for new users
    uint256 public constant MAX_REPUTATION = 10000 * 1e18;
    uint256 public constant MIN_REPUTATION = 1 * 1e18;        // Never goes to zero
    uint256 public constant REPUTATION_PRECISION = 1e18;
    
    // ============ State ============
    
    mapping(address => Participant) public participants;
    address[] public participantList;
    
    // Authorized updaters (Settlement contract, EigenTrust oracle)
    mapping(address => bool) public authorizedUpdaters;
    
    // ============ Modifiers ============
    
    modifier onlyAuthorized() {
        require(authorizedUpdaters[msg.sender], "Not authorized");
        _;
    }
    
    // ============ External Functions ============
    
    function getReputation(address _participant) external view returns (uint256) {
        if (!participants[_participant].exists) {
            return INITIAL_REPUTATION;
        }
        return participants[_participant]. reputationScore;
    }
    
    function getWeightedInfluence(
        address _participant, 
        uint256 _stakeAmount
    ) external view returns (uint256) {
        uint256 reputation = this.getReputation(_participant);
        // Weighted influence = stake × sqrt(reputation) to dampen whale effects
        return (_stakeAmount * sqrt(reputation)) / sqrt(REPUTATION_PRECISION);
    }
    
    function updateReputation(
        address _participant,
        uint256 _newScore
    ) external onlyAuthorized whenNotPaused {
        require(_newScore >= MIN_REPUTATION && _newScore <= MAX_REPUTATION, "Score out of bounds");
        
        uint256 oldScore = participants[_participant]. reputationScore;
        
        if (! participants[_participant].exists) {
            participants[_participant].exists = true;
            participantList.push(_participant);
        }
        
        participants[_participant].reputationScore = _newScore;
        participants[_participant].lastUpdateBlock = block.number;
        
        emit ReputationUpdated(_participant, oldScore, _newScore);
    }
    
    function batchUpdateReputation(
        address[] calldata _participants,
        uint256[] calldata _newScores
    ) external onlyAuthorized whenNotPaused {
        require(_participants.length == _newScores.length, "Length mismatch");
        
        for (uint256 i = 0; i < _participants.length; i++) {
            this.updateReputation(_participants[i], _newScores[i]);
        }
    }
    
    // ============ Internal Functions ============
    
    function sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        return y;
    }
}