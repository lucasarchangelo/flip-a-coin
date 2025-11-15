// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "../interfaces/IVRFCoordinatorV2.sol";

/**
 * @title MockVRFCoordinatorV2
 * @dev Mock implementation of Chainlink VRF Coordinator V2 for testing
 * @notice This contract simulates VRF behavior for development and testing
 */
contract MockVRFCoordinatorV2 is IVRFCoordinatorV2 {
    /// @dev Request tracking
    struct Request {
        address consumer;
        bytes32 keyHash;
        uint64 subId;
        uint16 minimumRequestConfirmations;
        uint32 callbackGasLimit;
        uint32 numWords;
        bool fulfilled;
        uint256[] randomWords;
    }

    /// @dev State variables
    mapping(uint256 => Request) public requests;
    uint256 public requestIdCounter;
    mapping(uint64 => address[]) public subscriptionConsumers;
    mapping(uint64 => uint96) public subscriptionBalances;
    mapping(uint64 => uint64) public subscriptionReqCounts;
    mapping(uint64 => address) public subscriptionOwners;

    /// @dev Events
    event RandomWordsRequested(
        uint256 indexed requestId,
        bytes32 keyHash,
        uint64 subId,
        uint16 minimumRequestConfirmations,
        uint32 callbackGasLimit,
        uint32 numWords
    );
    event RandomWordsFulfilled(uint256 indexed requestId, uint256[] randomWords);

    /// @dev Custom errors
    error MockVRFCoordinatorV2__InvalidSubscription();
    error MockVRFCoordinatorV2__InsufficientBalance();
    error MockVRFCoordinatorV2__RequestNotFound();
    error MockVRFCoordinatorV2__RequestAlreadyFulfilled();

    /// @dev Subscription ID counter
    uint64 private subscriptionIdCounter;

    /**
     * @dev Create a new subscription
     * @return subId The subscription ID
     */
    function createSubscription() external override returns (uint64 subId) {
        subId = ++subscriptionIdCounter;
        subscriptionOwners[subId] = msg.sender;
        subscriptionBalances[subId] = 0;
        subscriptionReqCounts[subId] = 0;
        subscriptionConsumers[subId] = new address[](0);
    }

    /**
     * @dev Request random words
     * @param keyHash The key hash
     * @param subId The subscription ID
     * @param minimumRequestConfirmations Minimum confirmations
     * @param callbackGasLimit Gas limit for callback
     * @param numWords Number of random words
     * @return requestId The request ID
     */
    function requestRandomWords(
        bytes32 keyHash,
        uint64 subId,
        uint16 minimumRequestConfirmations,
        uint32 callbackGasLimit,
        uint32 numWords
    ) external override returns (uint256 requestId) {
        // Validate subscription
        if (subscriptionOwners[subId] == address(0)) {
            revert MockVRFCoordinatorV2__InvalidSubscription();
        }

        // Check if consumer is authorized
        address[] memory consumers = subscriptionConsumers[subId];
        bool isAuthorized = false;
        for (uint256 i = 0; i < consumers.length; i++) {
            if (consumers[i] == msg.sender) {
                isAuthorized = true;
                break;
            }
        }
        require(isAuthorized, "MockVRFCoordinatorV2: Consumer not authorized");

        // Create request
        requestId = requestIdCounter++;
        requests[requestId] = Request({
            consumer: msg.sender,
            keyHash: keyHash,
            subId: subId,
            minimumRequestConfirmations: minimumRequestConfirmations,
            callbackGasLimit: callbackGasLimit,
            numWords: numWords,
            fulfilled: false,
            randomWords: new uint256[](0)
        });

        subscriptionReqCounts[subId]++;

        emit RandomWordsRequested(
            requestId,
            keyHash,
            subId,
            minimumRequestConfirmations,
            callbackGasLimit,
            numWords
        );

        return requestId;
    }

    /**
     * @dev Get subscription details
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
        override
        returns (
            uint96 balance,
            uint64 reqCount,
            address owner,
            address[] memory consumers
        )
    {
        return (
            subscriptionBalances[subId],
            subscriptionReqCounts[subId],
            subscriptionOwners[subId],
            subscriptionConsumers[subId]
        );
    }

    /**
     * @dev Add a consumer to a subscription
     * @param subId The subscription ID
     * @param consumer The consumer address
     */
    function addConsumer(uint64 subId, address consumer) external override {
        require(subscriptionOwners[subId] == msg.sender, "MockVRFCoordinatorV2: Not subscription owner");
        
        address[] storage consumers = subscriptionConsumers[subId];
        // Check if consumer already exists
        for (uint256 i = 0; i < consumers.length; i++) {
            if (consumers[i] == consumer) {
                return; // Already exists
            }
        }
        consumers.push(consumer);
    }

    /**
     * @dev Remove a consumer from a subscription
     * @param subId The subscription ID
     * @param consumer The consumer address
     */
    function removeConsumer(uint64 subId, address consumer) external override {
        require(subscriptionOwners[subId] == msg.sender, "MockVRFCoordinatorV2: Not subscription owner");
        
        address[] storage consumers = subscriptionConsumers[subId];
        for (uint256 i = 0; i < consumers.length; i++) {
            if (consumers[i] == consumer) {
                consumers[i] = consumers[consumers.length - 1];
                consumers.pop();
                break;
            }
        }
    }

    /**
     * @dev Receive native tokens for subscription funding
     */
    receive() external payable {
        // In a real coordinator, this would fund a specific subscription
        // For the mock, we'll just accept the payment
    }

    /**
     * @dev Create a subscription (for testing)
     * @param owner The subscription owner
     * @return subId The subscription ID
     */
    function createSubscription(address owner) external returns (uint64 subId) {
        subId = uint64(requestIdCounter++);
        subscriptionOwners[subId] = owner;
        subscriptionBalances[subId] = 1000000; // Mock balance
        return subId;
    }

    /**
     * @dev Fulfill a random words request (for testing)
     * @param requestId The request ID
     * @param randomWords The random words to fulfill with
     */
    function _fulfillRandomWords(uint256 requestId, uint256[] memory randomWords) internal {
        Request storage request = requests[requestId];
        if (request.consumer == address(0)) {
            revert MockVRFCoordinatorV2__RequestNotFound();
        }
        if (request.fulfilled) {
            revert MockVRFCoordinatorV2__RequestAlreadyFulfilled();
        }

        request.fulfilled = true;
        request.randomWords = randomWords;

        emit RandomWordsFulfilled(requestId, randomWords);

        // Call the consumer's fulfillRandomWords function
        (bool success, ) = request.consumer.call(
            abi.encodeWithSelector(
                IVRFConsumerBaseV2.fulfillRandomWords.selector,
                requestId,
                randomWords
            )
        );
        require(success, "MockVRFCoordinatorV2: Callback failed");
    }

    /**
     * @dev Generate random words for testing
     * @param requestId The request ID
     */
    function generateRandomWords(uint256 requestId) external {
        Request storage request = requests[requestId];
        require(request.consumer != address(0), "MockVRFCoordinatorV2: Request not found");
        require(!request.fulfilled, "MockVRFCoordinatorV2: Request already fulfilled");

        uint256[] memory randomWords = new uint256[](request.numWords);
        for (uint256 i = 0; i < request.numWords; i++) {
            randomWords[i] = uint256(keccak256(abi.encodePacked(block.timestamp, block.difficulty, requestId, i)));
        }

        _fulfillRandomWords(requestId, randomWords);
    }

    /**
     * @dev Fulfill a random words request (public function for testing)
     * @param requestId The request ID
     * @param randomWords The random words to fulfill with
     */
    function fulfillRandomWords(uint256 requestId, uint256[] memory randomWords) external {
        _fulfillRandomWords(requestId, randomWords);
    }

    /**
     * @dev Get request details
     * @param requestId The request ID
     * @return request The request details
     */
    function getRequest(uint256 requestId) external view returns (Request memory) {
        return requests[requestId];
    }
}
