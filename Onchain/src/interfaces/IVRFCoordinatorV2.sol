// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @title IVRFCoordinatorV2
 * @dev Interface for Chainlink VRF Coordinator V2
 * @notice This interface defines the functions needed to interact with Chainlink VRF
 */
interface IVRFCoordinatorV2 {
    /**
     * @dev Create a new subscription
     * @return subId The subscription ID
     */
    function createSubscription() external returns (uint64 subId);

    /**
     * @dev Request a set of random words
     * @param keyHash The key hash to use for the request
     * @param subId The subscription ID
     * @param minimumRequestConfirmations Minimum confirmations before fulfillment
     * @param callbackGasLimit Gas limit for the callback
     * @param numWords Number of random words to request
     * @return requestId The request ID
     */
    function requestRandomWords(
        bytes32 keyHash,
        uint64 subId,
        uint16 minimumRequestConfirmations,
        uint32 callbackGasLimit,
        uint32 numWords
    ) external returns (uint256 requestId);

    /**
     * @dev Get the configuration for a subscription
     * @param subId The subscription ID
     * @return balance The subscription balance
     * @return reqCount The request count
     * @return owner The subscription owner
     * @return consumers The list of consumer addresses
     */
    function getSubscription(
        uint64 subId
    )
        external
        view
        returns (
            uint96 balance,
            uint64 reqCount,
            address owner,
            address[] memory consumers
        );

    /**
     * @dev Add a consumer to a subscription
     * @param subId The subscription ID
     * @param consumer The consumer address
     */
    function addConsumer(uint64 subId, address consumer) external;

    /**
     * @dev Remove a consumer from a subscription
     * @param subId The subscription ID
     * @param consumer The consumer address
     */
    function removeConsumer(uint64 subId, address consumer) external;
}

/**
 * @title IVRFConsumerBaseV2
 * @dev Interface for VRF consumer contracts
 */
interface IVRFConsumerBaseV2 {
    /**
     * @dev Fulfill random words callback
     * @param requestId The request ID
     * @param randomWords Array of random words
     */
    function fulfillRandomWords(uint256 requestId, uint256[] memory randomWords) external;
}
