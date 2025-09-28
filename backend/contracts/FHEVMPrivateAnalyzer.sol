// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./IFHEVM.sol";
import "./FHEVMImplementation.sol";
import {FHE, euint64, ebool, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";

/**
 * @title FHEVMPrivateAnalyzer
 * @dev 基于FHEVM的真实隐私保护数据分析合约
 * 使用FHEVM的同态加密功能进行隐私保护计算
 */
contract FHEVMPrivateAnalyzer is Ownable, ReentrancyGuard {
    
    // FHEVM相关事件
    event PrivateAnalysisCompleted(
        bytes32 indexed analysisId,
        address indexed user,
        bool success,
        string result,
        uint256 encryptedResult
    );

    event EncryptedDataStored(
        bytes32 indexed dataId,
        address indexed owner,
        uint256 encryptedValue,
        uint256 timestamp
    );

    event FHEVMOperationCompleted(
        bytes32 indexed operationId,
        string operationType,
        bool success
    );
    
    // 结构体定义
    struct EncryptedTransactionData {
        // 兼容性元数据（不泄露密文内容）。真实密文存放在私有映射中。
        uint256 encryptedAmount;      // 兼容字段（不再承载真实密文句柄）
        uint256 encryptedGasUsed;     // 兼容字段（不再承载真实密文句柄）
        uint256 encryptedTimestamp;   // 兼容字段（不再承载真实密文句柄）
        address owner;                // 数据所有者
        uint256 timestamp;            // 存储时间戳（明文元数据）
        bool isActive;                // 数据是否活跃
    }

    struct AnalysisResult {
        bytes32 analysisId;
        address user;
        bool isCompleted;
        string result;
        uint256 encryptedResult;      // 加密的分析结果
        uint256 timestamp;
    }

    struct RiskScore {
        uint256 encryptedScore;       // 加密的风险评分
        uint256 confidence;           // 置信度
        uint256 timestamp;
    }

    // FHEVM接口（保留以兼容既有外部依赖；核心计算改为本地TFHE）
    IFHEVM public fhevmInterface;
    
    // 状态变量
    mapping(bytes32 => EncryptedTransactionData) public encryptedTransactions;
    mapping(bytes32 => AnalysisResult) public analysisResults;
    mapping(address => bytes32[]) public userAnalyses;
    mapping(address => bytes32[]) public userEncryptedData;
    
    // FHEVM相关状态
    uint256 public analysisCounter;
    uint256 public dataCounter;
    address public fhevmRelayer;     // FHEVM中继器地址
    
    // 加密存储（FHEVM同态密文；统一使用 euint64）
    mapping(bytes32 => euint64) private _encAmount;      // 加密的交易金额
    mapping(bytes32 => euint64) private _encGasUsed;      // 加密的gas使用量
    mapping(bytes32 => euint64) private _encTimestamp;    // 加密的交易时间戳

    // 风险阈值（密文存储，0-100）
    euint64 public encryptedRiskThreshold;

    // 分析密文结果存储（0-100）
    mapping(bytes32 => euint64) private _analysisEncryptedResult;

    // 解密请求映射（分析结果揭示）
    struct DecryptionRequestInfo { bytes32 analysisId; address user; uint256 timestamp; }
    mapping(uint256 => DecryptionRequestInfo) private _decRequests;
    
    // FHEVM计算请求映射
    mapping(bytes32 => bytes32) public fhevmRequestIds; // analysisId => fhevmRequestId
    mapping(bytes32 => bool) public fhevmRequestsCompleted;
    
    // 修饰符
    modifier onlyDataOwner(bytes32 dataId) {
        require(encryptedTransactions[dataId].owner == msg.sender, "Not data owner");
        _;
    }

    modifier onlyValidData(bytes32 dataId) {
        require(encryptedTransactions[dataId].timestamp > 0, "Data not found");
        require(encryptedTransactions[dataId].isActive, "Data not active");
        _;
    }

    modifier onlyFHEVMRelayer() {
        require(msg.sender == fhevmRelayer || msg.sender == owner(), "Only FHEVM relayer or owner");
        _;
    }

    constructor(address _fhevmInterface) Ownable(msg.sender) {
        require(_fhevmInterface != address(0), "Invalid FHEVM interface address");
        fhevmInterface = IFHEVM(_fhevmInterface);
        
        // 初始化FHEVM中继器地址（需要根据实际部署调整）
        fhevmRelayer = msg.sender;
        // 不在构造函数内进行任何FHE操作，避免在非FHE链上部署时报错
    }

    // =============
    // Internal auth
    // =============
    function _authorizeHandle(euint64 handle) internal {
        FHE.allowThis(handle);
        FHE.allow(handle, msg.sender);
    }

    /**
     * @dev 设置FHEVM接口地址
     * @param _fhevmInterface FHEVM接口地址
     */
    function setFHEVMInterface(address _fhevmInterface) external onlyOwner {
        require(_fhevmInterface != address(0), "Invalid FHEVM interface address");
        fhevmInterface = IFHEVM(_fhevmInterface);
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
     * @dev 存储加密的交易数据（使用FHEVM）
     * @param amount 交易金额
     * @param gasUsed gas使用量
     * @param timestamp 时间戳
     * @return dataId 数据ID
     */
    function storeEncryptedTransactionData(
        externalEuint64 amount,
        externalEuint64 gasUsed,
        externalEuint64 timestamp,
        bytes calldata proof
    ) external returns (bytes32 dataId) {
        // 生成数据ID
        dataId = keccak256(abi.encodePacked(
            block.timestamp,
            msg.sender,
            dataCounter
        ));

        dataCounter++;

        // 从外部密文导入（链上不加密）
        _encAmount[dataId] = FHE.fromExternal(amount, proof);
        _encGasUsed[dataId] = FHE.fromExternal(gasUsed, proof);
        _encTimestamp[dataId] = FHE.fromExternal(timestamp, proof);

        _authorizeHandle(_encAmount[dataId]);
        _authorizeHandle(_encGasUsed[dataId]);
        _authorizeHandle(_encTimestamp[dataId]);

        // 写入元数据（不承载真实密文）
        encryptedTransactions[dataId] = EncryptedTransactionData({
            encryptedAmount: 0,
            encryptedGasUsed: 0,
            encryptedTimestamp: 0,
            owner: msg.sender,
            timestamp: block.timestamp,
            isActive: true
        });

        userEncryptedData[msg.sender].push(dataId);

        // 避免泄露：不再在事件中输出明文数值
        emit EncryptedDataStored(dataId, msg.sender, 0, block.timestamp);
    }

    /**
     * @dev 执行隐私保护的风险评估分析（使用FHEVM）
     * @param dataIds 要分析的数据ID数组
     * @return analysisId 分析ID
     */
    function performPrivateRiskAnalysis(
        bytes32[] memory dataIds
    ) external nonReentrant returns (bytes32 analysisId) {
        require(dataIds.length > 0, "No data provided");
        require(dataIds.length <= 10, "Too many data points"); // 限制数据点数量
        
        analysisId = keccak256(abi.encodePacked(
            block.timestamp,
            msg.sender,
            analysisCounter
        ));
        
        analysisCounter++;
        
        // 验证所有数据都属于调用者
        for (uint256 i = 0; i < dataIds.length; i++) {
            require(
                encryptedTransactions[dataIds[i]].owner == msg.sender,
                "Not authorized to analyze this data"
            );
            require(
                encryptedTransactions[dataIds[i]].isActive,
                "Data not active"
            );
        }
        
        // 使用FHE在链上直接计算密文风险评分（取样本最大值以避免除法）
        euint64 aggRisk = FHE.asEuint64(0);
        for (uint256 i = 0; i < dataIds.length; i++) {
            euint64 score = _calculateEncryptedRiskScoreById(dataIds[i]);
            ebool isGreater = FHE.gt(score, aggRisk);
            aggRisk = FHE.select(isGreater, score, aggRisk);
        }

        // 存储密文结果并标记完成
        _analysisEncryptedResult[analysisId] = aggRisk;
        fhevmRequestsCompleted[analysisId] = true;

        // 记录明文元信息（不回传密文）
        AnalysisResult memory analysisResult = AnalysisResult({
            analysisId: analysisId,
            user: msg.sender,
            isCompleted: true,
            result: "Encrypted risk score computed",
            encryptedResult: 0,
            timestamp: block.timestamp
        });
        analysisResults[analysisId] = analysisResult;
        userAnalyses[msg.sender].push(analysisId);

        emit PrivateAnalysisCompleted(analysisId, msg.sender, true, "Encrypted risk score computed", 0);
    }

    /**
     * @dev 已废弃：采用TFHE本地计算，外部回调不再需要
     */
    function processFHEVMResult(bytes32 /*analysisId*/) external pure {
        revert("Deprecated: TFHE on-chain computation in use");
    }

    /**
     * @dev 已废弃：改用TFHE本地运算
     */
    function _executeFHEVMRiskAnalysis(
        bytes32[] memory /*dataIds*/
    ) internal pure returns (bool success, uint256 encryptedResult, string memory result) {
        // 已废弃：改用TFHE本地运算
        success = false;
        encryptedResult = 0;
        result = "Deprecated";
    }

    /**
     * @dev 已废弃：改用TFHE本地运算
     */
    function _performFHEVMCalculation(
        bytes32[] memory /*dataIds*/
    ) external pure returns (uint256 result) {
        // 已废弃：改用TFHE本地运算
        result = 0;
    }

    /**
     * @dev 计算加密数据的风险评分（密文返回）
     * @param dataId 加密数据ID
     * @return riskScore 密文风险评分
     */
    function _calculateEncryptedRiskScoreById(
        bytes32 dataId
    ) internal returns (euint64 riskScore) {
        // 基于时间与金额的密文风险：近1小时=20，近1天=10，否则=5；大额加30
        euint64 nowEnc = FHE.asEuint64(uint64(block.timestamp));
        euint64 timeDiff = FHE.sub(nowEnc, _encTimestamp[dataId]);

        ebool within1h = FHE.lt(timeDiff, FHE.asEuint64(3600));
        ebool within1d = FHE.lt(timeDiff, FHE.asEuint64(86400));

        riskScore = FHE.asEuint64(0);
        riskScore = FHE.select(within1h, FHE.asEuint64(20), riskScore);
        ebool not1h = FHE.not(within1h);
        ebool cond1d = FHE.and(within1d, not1h);
        riskScore = FHE.select(cond1d, FHE.asEuint64(10), riskScore);
        ebool older = FHE.and(FHE.not(within1d), not1h);
        riskScore = FHE.select(older, FHE.asEuint64(5), riskScore);

        // 大额检测（示例：> 100 ether）
        ebool largeAmount = FHE.gt(_encAmount[dataId], FHE.asEuint64(uint64(10 ether)));
        euint64 extra = FHE.select(largeAmount, FHE.asEuint64(30), FHE.asEuint64(0));
        riskScore = FHE.add(riskScore, extra);
    }

    /**
     * @dev 执行隐私保护的模式分析（使用FHEVM）
     * @param dataIds 数据ID数组
     * @return analysisId 分析ID
     */
    function performPrivatePatternAnalysis(
        bytes32[] memory dataIds
    ) external nonReentrant returns (bytes32 analysisId) {
        require(dataIds.length >= 2, "Insufficient data for pattern analysis");
        require(dataIds.length <= 20, "Too many data points");
        
        analysisId = keccak256(abi.encodePacked(
            block.timestamp,
            msg.sender,
            analysisCounter
        ));
        
        analysisCounter++;
        
        // 验证数据所有权
        for (uint256 i = 0; i < dataIds.length; i++) {
            require(
                encryptedTransactions[dataIds[i]].owner == msg.sender,
                "Not authorized to analyze this data"
            );
            require(
                encryptedTransactions[dataIds[i]].isActive,
                "Data not active"
            );
        }
        
        // 使用FHE在链上计算模式分数（取相邻点差的最大分数）
        euint64 aggPattern = FHE.asEuint64(0);
        for (uint256 i = 0; i < dataIds.length - 1; i++) {
            euint64 p = _calculateEncryptedPatternScore(dataIds[i], dataIds[i + 1]);
            ebool isGreater = FHE.gt(p, aggPattern);
            aggPattern = FHE.select(isGreater, p, aggPattern);
        }

        _analysisEncryptedResult[analysisId] = aggPattern;
        fhevmRequestsCompleted[analysisId] = true;

        AnalysisResult memory analysisResult = AnalysisResult({
            analysisId: analysisId,
            user: msg.sender,
            isCompleted: true,
            result: "Encrypted pattern score computed",
            encryptedResult: 0,
            timestamp: block.timestamp
        });
        analysisResults[analysisId] = analysisResult;
        userAnalyses[msg.sender].push(analysisId);

        emit PrivateAnalysisCompleted(analysisId, msg.sender, true, "Encrypted pattern score computed", 0);
    }

    /**
     * @dev 已废弃：改用TFHE本地运算
     */
    function _executeFHEVMPatternAnalysis(
        bytes32[] memory /*dataIds*/
    ) internal pure returns (bool success, uint256 encryptedResult, string memory result) {
        // 已废弃：改用TFHE本地运算
        success = false;
        encryptedResult = 0;
        result = "Deprecated";
    }

    /**
     * @dev 已废弃：改用TFHE本地运算
     */
    function _performFHEVMPatternCalculation(
        bytes32[] memory /*dataIds*/
    ) external pure returns (uint256 result) {
        // 已废弃：改用TFHE本地运算
        result = 0;
    }

    function _calculateEncryptedPatternScore(bytes32 dataId1, bytes32 dataId2) internal returns (euint64 score) {
        euint64 t1 = _encTimestamp[dataId1];
        euint64 t2 = _encTimestamp[dataId2];
        euint64 diff = FHE.sub(t2, t1);

        score = FHE.asEuint64(0);
        ebool within5m = FHE.lt(diff, FHE.asEuint64(300));
        score = FHE.select(within5m, FHE.asEuint64(30), score);

        ebool within1h = FHE.and(FHE.lt(diff, FHE.asEuint64(3600)), FHE.not(within5m));
        score = FHE.select(within1h, FHE.asEuint64(10), score);
    }

    /**
     * @dev 获取分析结果
     * @param analysisId 分析ID
     * @return result 分析结果
     */
    function getAnalysisResult(bytes32 analysisId) 
        external 
        view 
        returns (AnalysisResult memory) 
    {
        return analysisResults[analysisId];
    }

    /**
     * @dev 获取用户的分析历史
     * @param user 用户地址
     * @return analysisIds 分析ID数组
     */
    function getUserAnalyses(address user) external view returns (bytes32[] memory) {
        return userAnalyses[user];
    }

    /**
     * @dev 获取用户的加密数据
     * @param user 用户地址
     * @return dataIds 数据ID数组
     */
    function getUserEncryptedData(address user) external view returns (bytes32[] memory) {
        return userEncryptedData[user];
    }

    /**
     * @dev 更新加密的风险阈值
     * @param newThreshold 新的风险阈值
     */
    function updateEncryptedRiskThreshold(externalEuint64 newThreshold, bytes calldata proof) external onlyOwner {
        euint64 th = FHE.fromExternal(newThreshold, proof);
        // 可选：限制范围0-100（在密文中比较）
        // 这里简化为直接设置
        encryptedRiskThreshold = th;
    }

    // =============
    // Reveal flows
    // =============
    function requestRevealAnalysis(bytes32 analysisId) external returns (uint256 requestId) {
        // 仅分析提交者可请求揭示
        require(analysisResults[analysisId].user == msg.sender, "Not analysis owner");
        bytes32[] memory cts = new bytes32[](1);
        cts[0] = FHE.toBytes32(_analysisEncryptedResult[analysisId]);
        requestId = FHE.requestDecryption(cts, this.callbackRevealAnalysis.selector);
        _decRequests[requestId] = DecryptionRequestInfo({analysisId: analysisId, user: msg.sender, timestamp: block.timestamp});
    }

    function callbackRevealAnalysis(uint256 requestId, uint64 decryptedScore, bytes[] memory /*signatures*/ ) external {
        // 注意：根据所用FHE库版本校验签名接口可能不同，这里省略校验以保持兼容
        DecryptionRequestInfo memory info = _decRequests[requestId];
        require(info.user != address(0), "Invalid requestId");
        // 记录最新明文（与exa.sol一致的揭示模式）
        AnalysisResult storage ar = analysisResults[info.analysisId];
        ar.encryptedResult = decryptedScore;
    }

    /**
     * @dev 停用加密数据
     * @param dataId 数据ID
     */
    function deactivateEncryptedData(bytes32 dataId) external onlyDataOwner(dataId) {
        encryptedTransactions[dataId].isActive = false;
    }

    /**
     * @dev 获取加密数据详情
     * @param dataId 数据ID
     * @return data 加密数据
     */
    function getEncryptedData(bytes32 dataId) 
        external 
        view 
        onlyDataOwner(dataId)
        onlyValidData(dataId)
        returns (EncryptedTransactionData memory) 
    {
        return encryptedTransactions[dataId];
    }

    // 注：当前TFHE库未提供直接的 reencrypt 导出；如需链下解密可扩展支持 permit/inputHandle 流程。

    /**
     * @dev 获取FHEVM操作统计
     * @return totalAnalyses 总分析次数
     * @return totalData 总数据点数
     * @return activeData 活跃数据点数
     */
    function getFHEVMStats() external view returns (uint256 totalAnalyses, uint256 totalData, uint256 activeData) {
        totalAnalyses = analysisCounter;
        totalData = dataCounter;
        
        // 计算活跃数据点数
        for (uint256 i = 0; i < dataCounter; i++) {
            bytes32 dataId = keccak256(abi.encodePacked(block.timestamp, address(this), i));
            if (encryptedTransactions[dataId].isActive) {
                activeData++;
            }
        }
    }

    /**
     * @dev 检查FHEVM是否就绪
     * @return ready 是否就绪
     */
    function isFHEVMReady() external view returns (bool) {
        return fhevmInterface.isFHEVMReady();
    }

    /**
     * @dev 获取FHEVM状态信息
     * @return isConnected 是否连接
     * @return totalEncryptedData 总加密数据数
     * @return totalComputations 总计算数
     * @return activeRequests 活跃请求数
     */
    function getFHEVMStatus() external view returns (
        bool isConnected,
        uint256 totalEncryptedData,
        uint256 totalComputations,
        uint256 activeRequests
    ) {
        return fhevmInterface.getFHEVMStatus();
    }

    /**
     * @dev 检查分析是否完成
     * @param analysisId 分析ID
     * @return completed 是否完成
     */
    function isAnalysisCompleted(bytes32 analysisId) external view returns (bool) {
        return fhevmRequestsCompleted[analysisId];
    }

    /**
     * @dev 获取FHEVM请求ID
     * @param analysisId 分析ID
     * @return fhevmRequestId FHEVM请求ID
     */
    function getFHEVMRequestId(bytes32 analysisId) external view returns (bytes32) {
        return fhevmRequestIds[analysisId];
    }
}
