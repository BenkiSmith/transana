// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title IFHEVM
 * @dev FHEVM同态加密接口合约
 * 定义与FHEVM网络交互的标准接口
 */
interface IFHEVM {
    
    // FHEVM事件
    event FHEVMEncryptionRequested(
        bytes32 indexed requestId,
        address indexed requester,
        uint256 dataType,
        uint256 timestamp
    );
    
    event FHEVMDecryptionRequested(
        bytes32 indexed requestId,
        address indexed requester,
        bytes32 encryptedDataId,
        uint256 timestamp
    );
    
    event FHEVMComputationRequested(
        bytes32 indexed requestId,
        address indexed requester,
        bytes32[] encryptedDataIds,
        uint8 operationType,
        uint256 timestamp
    );
    
    event FHEVMResultReceived(
        bytes32 indexed requestId,
        bytes32 resultId,
        bool success,
        uint256 timestamp
    );
    
    // 结构体定义
    struct EncryptedData {
        bytes32 dataId;
        address owner;
        uint256 encryptedValue;
        uint256 dataType; // 1: amount, 2: gasUsed, 3: timestamp, 4: riskScore
        uint256 timestamp;
        bool isActive;
    }
    
    struct ComputationRequest {
        bytes32 requestId;
        address requester;
        bytes32[] inputDataIds;
        uint8 operationType; // 1: add, 2: multiply, 3: compare, 4: riskAnalysis, 5: patternAnalysis
        uint256 timestamp;
        bool isCompleted;
        bytes32 resultId;
    }
    
    struct ComputationResult {
        bytes32 resultId;
        bytes32 requestId;
        uint256 encryptedResult;
        bool success;
        string errorMessage;
        uint256 timestamp;
    }
    
    // 函数接口
    function requestEncryption(
        uint256 data,
        uint256 dataType
    ) external returns (bytes32 dataId);
    
    function requestDecryption(
        bytes32 encryptedDataId
    ) external returns (uint256 decryptedValue);
    
    function requestComputation(
        bytes32[] memory inputDataIds,
        uint8 operationType
    ) external returns (bytes32 requestId);
    
    function getEncryptedData(
        bytes32 dataId
    ) external view returns (EncryptedData memory);
    
    function getComputationResult(
        bytes32 requestId
    ) external view returns (ComputationResult memory);
    
    function isFHEVMReady() external view returns (bool);
    
    function getFHEVMStatus() external view returns (
        bool isConnected,
        uint256 totalEncryptedData,
        uint256 totalComputations,
        uint256 activeRequests
    );
}
