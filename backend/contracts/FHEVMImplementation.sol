// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./IFHEVM.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {FHE, euint64, euint8, ebool} from "@fhevm/solidity/lib/FHE.sol";

/**
 * @title FHEVMImplementation
 * @dev FHEVM同态加密实现合约
 * 提供与FHEVM网络的实际交互功能
 */
contract FHEVMImplementation is IFHEVM, Ownable, ReentrancyGuard {
    
    // 状态变量
    mapping(bytes32 => EncryptedData) public encryptedData;
    mapping(bytes32 => ComputationRequest) public computationRequests;
    mapping(bytes32 => ComputationResult) public computationResults;
    mapping(address => bytes32[]) public userEncryptedData;
    mapping(address => bytes32[]) public userComputationRequests;
    
    // 加密存储（FHEVM同态密文）
    // 说明：采用 euint64 统一存储数值（上层按业务缩放）
    mapping(bytes32 => euint64) private _encAmount;      // dataType = 1
    mapping(bytes32 => euint64) private _encGasUsed;      // dataType = 2
    mapping(bytes32 => euint64) private _encTimestamp;    // dataType = 3
    mapping(bytes32 => euint8)  private _encRiskScore;    // dataType = 4（0-100）
    
    // 计算结果密文（按 resultId 存储）
    mapping(bytes32 => euint64) private _encComputationResults;
    
    uint256 public dataCounter;
    uint256 public requestCounter;
    address public fhevmRelayer;
    bool public isFHEVMConnected;
    
    // 修饰符
    modifier onlyFHEVMRelayer() {
        require(msg.sender == fhevmRelayer || msg.sender == owner(), "Only FHEVM relayer or owner");
        _;
    }
    
    modifier onlyDataOwner(bytes32 dataId) {
        require(encryptedData[dataId].owner == msg.sender, "Not data owner");
        _;
    }
    
    constructor() Ownable(msg.sender) {
        fhevmRelayer = msg.sender;
        isFHEVMConnected = true; // FHEVM网络可用
    }

    // =============
    // Internal auth
    // =============
    function _authorizeHandle(euint64 handle) internal {
        FHE.allowThis(handle);
        FHE.allow(handle, msg.sender);
    }
    function _authorizeHandle(euint8 handle) internal {
        FHE.allowThis(handle);
        FHE.allow(handle, msg.sender);
    }
    
    /**
     * @dev 设置FHEVM中继器地址
     * @param relayerAddress 中继器地址
     */
    function setFHEVMRelayer(address relayerAddress) external onlyOwner {
        require(relayerAddress != address(0), "Invalid relayer address");
        fhevmRelayer = relayerAddress;
    }
    
    /**
     * @dev 设置FHEVM连接状态
     * @param connected 连接状态
     */
    function setFHEVMConnection(bool connected) external onlyOwner {
        isFHEVMConnected = connected;
    }
    
    /**
     * @dev 请求数据加密
     * @param data 要加密的数据
     * @param dataType 数据类型
     * @return dataId 加密数据ID
     */
    function requestEncryption(
        uint256 data,
        uint256 dataType
    ) external override nonReentrant returns (bytes32 dataId) {
        // 禁止在链上进行明文加密；请改用外部密文输入（externalEuint + proof）
        revert("On-chain plaintext encryption disabled. Use external ciphertext inputs");
    }
    
    /**
     * @dev 请求数据解密
     * @param encryptedDataId 加密数据ID
     * @return decryptedValue 解密后的值
     */
    function requestDecryption(
        bytes32 encryptedDataId
    ) external override onlyDataOwner(encryptedDataId) nonReentrant returns (uint256 decryptedValue) {
        require(isFHEVMConnected, "FHEVM not connected");
        require(encryptedData[encryptedDataId].isActive, "Data not active");
        
        // 真实FHEVM/TFHE不支持链上直接解密；需通过permit/reencrypt到用户公钥在链下解密
        revert("Decryption not supported on-chain. Use client-side permit/reencrypt");
    }
    
    /**
     * @dev 请求同态计算
     * @param inputDataIds 输入数据ID数组
     * @param operationType 操作类型
     * @return requestId 请求ID
     */
    function requestComputation(
        bytes32[] memory inputDataIds,
        uint8 operationType
    ) external override nonReentrant returns (bytes32 requestId) {
        require(isFHEVMConnected, "FHEVM not connected");
        require(inputDataIds.length > 0, "No input data");
        require(operationType >= 1 && operationType <= 5, "Invalid operation type");
        
        // 验证所有输入数据都属于调用者
        for (uint256 i = 0; i < inputDataIds.length; i++) {
            require(
                encryptedData[inputDataIds[i]].owner == msg.sender,
                "Not authorized to use this data"
            );
            require(
                encryptedData[inputDataIds[i]].isActive,
                "Data not active"
            );
        }
        
        requestId = keccak256(abi.encodePacked(
            block.timestamp,
            msg.sender,
            requestCounter,
            operationType
        ));
        
        requestCounter++;
        
        computationRequests[requestId] = ComputationRequest({
            requestId: requestId,
            requester: msg.sender,
            inputDataIds: inputDataIds,
            operationType: operationType,
            timestamp: block.timestamp,
            isCompleted: false,
            resultId: bytes32(0)
        });
        
        userComputationRequests[msg.sender].push(requestId);
        
        emit FHEVMComputationRequested(
            requestId,
            msg.sender,
            inputDataIds,
            operationType,
            block.timestamp
        );
        
        // 使用FHE执行密文计算（同步记录结果）
        _processComputationAsync(requestId);
        
        return requestId;
    }
    
    /**
     * @dev 获取加密数据
     * @param dataId 数据ID
     * @return data 加密数据
     */
    function getEncryptedData(
        bytes32 dataId
    ) external view override returns (EncryptedData memory) {
        return encryptedData[dataId];
    }
    
    /**
     * @dev 获取计算结果
     * @param requestId 请求ID
     * @return result 计算结果
     */
    function getComputationResult(
        bytes32 requestId
    ) external view override returns (ComputationResult memory) {
        return computationResults[requestId];
    }
    
    /**
     * @dev 检查FHEVM是否就绪
     * @return ready 是否就绪
     */
    function isFHEVMReady() external view override returns (bool) {
        return isFHEVMConnected;
    }
    
    /**
     * @dev 获取FHEVM状态
     * @return isConnected 是否连接
     * @return totalEncryptedData 总加密数据数
     * @return totalComputations 总计算数
     * @return activeRequests 活跃请求数
     */
    function getFHEVMStatus() external view override returns (
        bool isConnected,
        uint256 totalEncryptedData,
        uint256 totalComputations,
        uint256 activeRequests
    ) {
        isConnected = isFHEVMConnected;
        totalEncryptedData = dataCounter;
        totalComputations = requestCounter;
        
        // 计算活跃请求数
        activeRequests = 0;
        for (uint256 i = 0; i < requestCounter; i++) {
            bytes32 reqId = keccak256(abi.encodePacked(block.timestamp, address(this), i));
            if (!computationRequests[reqId].isCompleted) {
                activeRequests++;
            }
        }
    }
    
    /**
     * @dev 处理异步计算（内部函数）
     * @param requestId 请求ID
     */
    function _processComputationAsync(bytes32 requestId) internal {
        ComputationRequest storage request = computationRequests[requestId];
        
        // 示例：operationType = 1 (加法，针对amount) 与 3 (比较最大值)
        if (request.operationType == 1) {
            euint64 acc = FHE.asEuint64(0);
            for (uint256 i = 0; i < request.inputDataIds.length; i++) {
                acc = FHE.add(acc, _encAmount[request.inputDataIds[i]]);
            }
            bytes32 resultId = keccak256(abi.encodePacked(requestId, block.timestamp, uint256(1)));
            _encComputationResults[resultId] = acc;
            computationResults[resultId] = ComputationResult({
                resultId: resultId,
                requestId: requestId,
                encryptedResult: 0, // 不回传密文
                success: true,
                errorMessage: "",
                timestamp: block.timestamp
            });
            request.isCompleted = true;
            request.resultId = resultId;
            emit FHEVMResultReceived(requestId, resultId, true, block.timestamp);
            return;
        }
        if (request.operationType == 3) {
            euint64 best = _encAmount[request.inputDataIds[0]];
            for (uint256 i = 1; i < request.inputDataIds.length; i++) {
                ebool greater = FHE.gt(_encAmount[request.inputDataIds[i]], best);
                best = FHE.select(greater, _encAmount[request.inputDataIds[i]], best);
            }
            bytes32 resultId = keccak256(abi.encodePacked(requestId, block.timestamp, uint256(3)));
            _encComputationResults[resultId] = best;
            computationResults[resultId] = ComputationResult({
                resultId: resultId,
                requestId: requestId,
                encryptedResult: 0,
                success: true,
                errorMessage: "",
                timestamp: block.timestamp
            });
            request.isCompleted = true;
            request.resultId = resultId;
            emit FHEVMResultReceived(requestId, resultId, true, block.timestamp);
            return;
        }
        
        // 其他运算暂未实现
        bytes32 emptyResultId = keccak256(abi.encodePacked(requestId, block.timestamp, uint256(0)));
        computationResults[emptyResultId] = ComputationResult({
            resultId: emptyResultId,
            requestId: requestId,
            encryptedResult: 0,
            success: false,
            errorMessage: "Operation not implemented",
            timestamp: block.timestamp
        });
        request.isCompleted = true;
        request.resultId = emptyResultId;
        emit FHEVMResultReceived(requestId, emptyResultId, false, block.timestamp);
    }
    
    /**
     * @dev 模拟FHEVM计算
     * @param inputDataIds 输入数据ID数组
     * @param operationType 操作类型
     * @return result 计算结果
     */
    // 删除模拟计算：改为TFHE真实密文计算（见 _processComputationAsync）
    
    /**
     * @dev 计算风险评分
     * @param inputDataIds 输入数据ID数组
     * @return score 风险评分
     */
    // 删除基于明文元数据的模拟风险评分
    
    /**
     * @dev 计算模式评分
     * @param inputDataIds 输入数据ID数组
     * @return score 模式评分
     */
    // 删除基于明文元数据的模拟模式评分
    
    /**
     * @dev 模拟加密
     * @param data 原始数据
     * @return encrypted 加密后的数据
     */
    // 删除模拟加密/解密，改为TFHE密文存储
    
    /**
     * @dev 模拟解密
     * @param encrypted 加密数据
     * @return decrypted 解密后的数据
     */
    // 删除模拟加密/解密，改为TFHE密文存储
    
    /**
     * @dev 获取用户的加密数据
     * @param user 用户地址
     * @return dataIds 数据ID数组
     */
    function getUserEncryptedData(address user) external view returns (bytes32[] memory) {
        return userEncryptedData[user];
    }
    
    /**
     * @dev 获取用户的计算请求
     * @param user 用户地址
     * @return requestIds 请求ID数组
     */
    function getUserComputationRequests(address user) external view returns (bytes32[] memory) {
        return userComputationRequests[user];
    }
}
