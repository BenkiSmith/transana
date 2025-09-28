// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./FHEVMPrivateAnalyzer.sol";

/**
 * @title TransactionAnalyzer
 * @dev 交易分析智能合约，提供链上交易数据验证和风险检测
 * 集成FHEVM隐私保护功能
 */
contract TransactionAnalyzer is Ownable, ReentrancyGuard {

    // 事件定义
    event TransactionAnalyzed(
        bytes32 indexed transactionHash,
        address indexed user,
        uint256 riskScore,
        bool isSuspicious,
        string analysisResult
    );

    event RiskThresholdUpdated(uint256 oldThreshold, uint256 newThreshold);
    event SuspiciousAddressAdded(address indexed suspiciousAddress, string reason);
    event SuspiciousAddressRemoved(address indexed suspiciousAddress);

    // 结构体定义
    struct TransactionData {
        address from;
        address to;
        uint256 value;
        uint256 gasUsed;
        uint256 timestamp;
        bytes32 transactionHash;
        bool isVerified;
    }

    struct RiskAnalysis {
        uint256 riskScore; // 已废弃：改为FHEVM密文分析结果揭示
        bool isSuspicious; // 已废弃
        string[] riskFactors; // 已废弃
        uint256 timestamp;
    }

    // 状态变量
    uint256 private _transactionCounter;
    uint256 public riskThreshold = 70; // 风险阈值
    
    // FHEVM集成
    FHEVMPrivateAnalyzer public fhevmAnalyzer;
    bool public fhevmEnabled = false;
    
    // 存储映射
    mapping(bytes32 => TransactionData) public transactions;
    mapping(bytes32 => RiskAnalysis) public riskAnalyses; // 兼容旧接口，不再使用明文评分
    // 交易到FHEVM分析ID映射
    mapping(bytes32 => bytes32) public txToFHEVMAnalysisId;
    mapping(address => bool) public suspiciousAddresses;
    mapping(address => uint256) public addressRiskScores;
    
    // 交易历史记录
    mapping(address => bytes32[]) public userTransactions;
    
    // FHEVM相关事件
    event FHEVMAnalysisRequested(
        bytes32 indexed transactionHash,
        address indexed user,
        bytes32 fhevmAnalysisId
    );
    
    event FHEVMAnalysisCompleted(
        bytes32 indexed transactionHash,
        bytes32 indexed fhevmAnalysisId,
        bool success,
        string result
    );
    
    // 修饰符
    modifier onlyValidAddress(address addr) {
        require(addr != address(0), "Invalid address");
        _;
    }

    modifier onlyValidRiskScore(uint256 score) {
        require(score <= 100, "Risk score must be <= 100");
        _;
    }

    constructor() Ownable(msg.sender) {}

    /**
     * @dev 设置FHEVM分析器地址
     * @param fhevmAnalyzerAddress FHEVM分析器合约地址
     */
    function setFHEVMAnalyzer(address fhevmAnalyzerAddress) external onlyOwner {
        require(fhevmAnalyzerAddress != address(0), "Invalid FHEVM analyzer address");
        fhevmAnalyzer = FHEVMPrivateAnalyzer(fhevmAnalyzerAddress);
        fhevmEnabled = true;
    }

    /**
     * @dev 启用或禁用FHEVM功能
     * @param enabled 是否启用
     */
    function setFHEVMEnabled(bool enabled) external onlyOwner {
        fhevmEnabled = enabled;
    }

    /**
     * @dev 添加交易数据（不在链上进行明文风险分析）
     */
    function addTransaction(
        address from,
        address to,
        uint256 value,
        uint256 gasUsed,
        bytes32 transactionHash
    ) external onlyOwner onlyValidAddress(from) onlyValidAddress(to) {
        require(transactions[transactionHash].timestamp == 0, "Transaction already exists");
        
        TransactionData memory txData = TransactionData({
            from: from,
            to: to,
            value: value,
            gasUsed: gasUsed,
            timestamp: block.timestamp,
            transactionHash: transactionHash,
            isVerified: true
        });
        
        transactions[transactionHash] = txData;
        userTransactions[from].push(transactionHash);
        userTransactions[to].push(transactionHash);
        
        _transactionCounter++;

        // 使用FHEVM进行同态加密分析：此处不导入密文，需在外部调用分析器
        if (fhevmEnabled && address(fhevmAnalyzer) != address(0)) {
            // 仅记录需要外部触发的分析；本函数不进行密文导入
        }
    }

    function _analyzeTransaction(TransactionData memory /*unused*/) internal pure {}

    /**
     * @dev 获取交易分析结果（兼容旧接口）
     */
    function getTransactionAnalysis(bytes32 transactionHash) 
        external 
        view 
        returns (RiskAnalysis memory analysis) 
    {
        require(transactions[transactionHash].timestamp > 0, "Transaction not found");
        analysis = riskAnalyses[transactionHash];
        return analysis;
    }

    function getTxFHEVMAnalysisId(bytes32 transactionHash) external view returns (bytes32) {
        return txToFHEVMAnalysisId[transactionHash];
    }

    /**
     * @dev 获取用户交易历史
     * @param user 用户地址
     * @return transactionHashes 交易哈希数组
     */
    function getUserTransactions(address user) 
        external 
        view 
        onlyValidAddress(user)
        returns (bytes32[] memory) 
    {
        return userTransactions[user];
    }

    /**
     * @dev 添加可疑地址
     * @param suspiciousAddress 可疑地址
     * @param reason 原因
     */
    function addSuspiciousAddress(address suspiciousAddress, string memory reason) 
        external 
        onlyOwner 
        onlyValidAddress(suspiciousAddress) 
    {
        suspiciousAddresses[suspiciousAddress] = true;
        emit SuspiciousAddressAdded(suspiciousAddress, reason);
    }

    /**
     * @dev 移除可疑地址
     * @param suspiciousAddress 可疑地址
     */
    function removeSuspiciousAddress(address suspiciousAddress) 
        external 
        onlyOwner 
        onlyValidAddress(suspiciousAddress) 
    {
        suspiciousAddresses[suspiciousAddress] = false;
        emit SuspiciousAddressRemoved(suspiciousAddress);
    }

    /**
     * @dev 设置地址风险评分
     * @param addr 地址
     * @param riskScore 风险评分
     */
    function setAddressRiskScore(address addr, uint256 riskScore) 
        external 
        onlyOwner 
        onlyValidAddress(addr)
        onlyValidRiskScore(riskScore) 
    {
        addressRiskScores[addr] = riskScore;
    }

    /**
     * @dev 更新风险阈值
     * @param newThreshold 新的风险阈值
     */
    function updateRiskThreshold(uint256 newThreshold) 
        external 
        onlyOwner 
        onlyValidRiskScore(newThreshold) 
    {
        uint256 oldThreshold = riskThreshold;
        riskThreshold = newThreshold;
        emit RiskThresholdUpdated(oldThreshold, newThreshold);
    }

    /**
     * @dev 获取总交易数
     * @return count 交易总数
     */
    function getTotalTransactions() external view returns (uint256) {
        return _transactionCounter;
    }

    /**
     * @dev 检查地址是否为可疑地址
     * @param addr 地址
     * @return isSuspicious 是否可疑
     */
    function isSuspiciousAddress(address addr) external view returns (bool) {
        return suspiciousAddresses[addr];
    }

    /**
     * @dev 请求FHEVM隐私分析
     * @param transactionHash 交易哈希
     * @param encryptedAmount 加密的交易金额
     * @param encryptedGasUsed 加密的gas使用量
     * @param encryptedTimestamp 加密的时间戳
     * @return fhevmAnalysisId FHEVM分析ID
     */
    function requestFHEVMAnalysis(
        bytes32 transactionHash,
        uint256 encryptedAmount,
        uint256 encryptedGasUsed,
        uint256 encryptedTimestamp
    ) external returns (bytes32 fhevmAnalysisId) {
        require(fhevmEnabled, "FHEVM not enabled");
        require(address(fhevmAnalyzer) != address(0), "FHEVM analyzer not set");
        require(transactions[transactionHash].timestamp > 0, "Transaction not found");
        
        // 兼容旧接口：这里的 encrypted* 参数应为链下密文句柄，透传给分析器的 fromExternal 接口
        revert("Use analyzer.storeEncryptedTransactionData(externalEuint64,...) with proof");
        
        // 不再在此处进行链上“加密”，要求调用方直接调用分析器的新签名
    }

    /**
     * @dev 获取FHEVM分析结果
     * @param fhevmAnalysisId FHEVM分析ID
     * @return result 分析结果
     */
    function getFHEVMAnalysisResult(bytes32 fhevmAnalysisId) 
        external 
        view 
        returns (FHEVMPrivateAnalyzer.AnalysisResult memory result) 
    {
        require(fhevmEnabled, "FHEVM not enabled");
        require(address(fhevmAnalyzer) != address(0), "FHEVM analyzer not set");
        
        return fhevmAnalyzer.getAnalysisResult(fhevmAnalysisId);
    }

    /**
     * @dev 执行FHEVM模式分析
     * @param transactionHashes 交易哈希数组
     * @param encryptedAmounts 加密的交易金额数组
     * @param encryptedGasUsed 加密的gas使用量数组
     * @param encryptedTimestamps 加密的时间戳数组
     * @return fhevmAnalysisId FHEVM分析ID
     */
    function performFHEVMPatternAnalysis(
        bytes32[] memory transactionHashes,
        uint256[] memory encryptedAmounts,
        uint256[] memory encryptedGasUsed,
        uint256[] memory encryptedTimestamps
    ) external returns (bytes32 fhevmAnalysisId) {
        require(fhevmEnabled, "FHEVM not enabled");
        require(address(fhevmAnalyzer) != address(0), "FHEVM analyzer not set");
        require(transactionHashes.length == encryptedAmounts.length, "Array length mismatch");
        require(transactionHashes.length == encryptedGasUsed.length, "Array length mismatch");
        require(transactionHashes.length == encryptedTimestamps.length, "Array length mismatch");
        require(transactionHashes.length >= 2, "Need at least 2 transactions for pattern analysis");
        
        // 存储所有加密数据
        bytes32[] memory dataIds = new bytes32[](transactionHashes.length);
        // 不在此函数中进行密文导入；请直接在外部逐笔调用分析器的 fromExternal 存储函数后传入 dataIds
        revert("Provide pre-imported dataIds to analyzer.performPrivatePatternAnalysis");
        
        // 执行FHEVM模式分析
        // 不可达
    }

    /**
     * @dev 获取FHEVM统计信息
     * @return totalAnalyses 总分析次数
     * @return totalData 总数据点数
     * @return activeData 活跃数据点数
     */
    function getFHEVMStats() external view returns (uint256 totalAnalyses, uint256 totalData, uint256 activeData) {
        if (fhevmEnabled && address(fhevmAnalyzer) != address(0)) {
            return fhevmAnalyzer.getFHEVMStats();
        }
        return (0, 0, 0);
    }

    /**
     * @dev 检查FHEVM是否可用
     * @return isAvailable 是否可用
     */
    function isFHEVMAvailable() external view returns (bool isAvailable) {
        return fhevmEnabled && address(fhevmAnalyzer) != address(0);
    }

    /**
     * @dev 内部函数：连接字符串数组
     * @param strings 字符串数组
     * @return result 连接后的字符串
     */
    function _joinStrings(string[] memory strings) internal pure returns (string memory) {
        if (strings.length == 0) {
            return "";
        }
        
        string memory result = strings[0];
        for (uint256 i = 1; i < strings.length; i++) {
            result = string(abi.encodePacked(result, ", ", strings[i]));
        }
        return result;
    }
}
