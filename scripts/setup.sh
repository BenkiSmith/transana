#!/bin/bash

# 交易分析DApp项目设置脚本

set -e

echo "🚀 开始设置交易分析DApp项目..."

# 检查Node.js版本
echo "📋 检查Node.js版本..."
if ! command -v node &> /dev/null; then
    echo "❌ Node.js未安装，请先安装Node.js 18+"
    exit 1
fi

NODE_VERSION=$(node -v | cut -d'v' -f2 | cut -d'.' -f1)
if [ "$NODE_VERSION" -lt 18 ]; then
    echo "❌ Node.js版本过低，需要18+，当前版本: $(node -v)"
    exit 1
fi

echo "✅ Node.js版本检查通过: $(node -v)"

# 检查npm版本
echo "📋 检查npm版本..."
if ! command -v npm &> /dev/null; then
    echo "❌ npm未安装"
    exit 1
fi

echo "✅ npm版本: $(npm -v)"

# 安装根目录依赖
echo "📦 安装根目录依赖..."
npm install

# 安装前端依赖
echo "📦 安装前端依赖..."
cd frontend
npm install
cd ..

# 安装后端依赖
echo "📦 安装后端依赖..."
cd backend
npm install
cd ..

# 创建环境变量文件
echo "⚙️ 创建环境变量文件..."

# 前端环境变量
if [ ! -f "frontend/.env" ]; then
    echo "创建前端环境变量文件..."
    cp frontend/env.example frontend/.env
    echo "✅ 前端环境变量文件已创建: frontend/.env"
    echo "⚠️  请编辑 frontend/.env 文件并配置必要的环境变量"
else
    echo "✅ 前端环境变量文件已存在"
fi

# 后端环境变量
if [ ! -f "backend/.env" ]; then
    echo "创建后端环境变量文件..."
    cp backend/env.example backend/.env
    echo "✅ 后端环境变量文件已创建: backend/.env"
    echo "⚠️  请编辑 backend/.env 文件并配置必要的环境变量"
else
    echo "✅ 后端环境变量文件已存在"
fi

# 创建必要的目录
echo "📁 创建必要的目录..."
mkdir -p backend/deployments
mkdir -p backend/cache
mkdir -p backend/artifacts
mkdir -p logs

# 检查Docker（可选）
echo "🐳 检查Docker..."
if command -v docker &> /dev/null; then
    echo "✅ Docker已安装: $(docker --version)"
    if command -v docker-compose &> /dev/null; then
        echo "✅ Docker Compose已安装: $(docker-compose --version)"
    else
        echo "⚠️  Docker Compose未安装，如需使用Docker部署请先安装"
    fi
else
    echo "⚠️  Docker未安装，如需使用Docker部署请先安装"
fi

# 编译智能合约
echo "🔨 编译智能合约..."
cd backend
npx hardhat compile
cd ..

echo "✅ 智能合约编译完成"

# 运行测试
echo "🧪 运行测试..."
cd backend
npm test
cd ..

echo "✅ 测试通过"

# 创建启动脚本
echo "📝 创建启动脚本..."

# 开发环境启动脚本
cat > start-dev.sh << 'EOF'
#!/bin/bash
echo "🚀 启动开发环境..."

# 启动后端
cd backend
npm run dev &
BACKEND_PID=$!

# 等待后端启动
sleep 5

# 启动前端
cd ../frontend
npm run dev &
FRONTEND_PID=$!

echo "✅ 开发环境已启动"
echo "📊 后端API: http://localhost:3001"
echo "🌐 前端应用: http://localhost:3003"
echo ""
echo "按 Ctrl+C 停止服务"

# 等待用户中断
trap "kill $BACKEND_PID $FRONTEND_PID; exit" INT
wait
EOF

chmod +x start-dev.sh

# 生产环境启动脚本
cat > start-prod.sh << 'EOF'
#!/bin/bash
echo "🚀 启动生产环境..."

# 构建前端
cd frontend
npm run build
cd ..

# 启动后端
cd backend
npm start &
BACKEND_PID=$!

# 等待后端启动
sleep 5

# 启动前端服务器
cd ../frontend
npx serve -s dist -l 3003 &
FRONTEND_PID=$!

echo "✅ 生产环境已启动"
echo "📊 后端API: http://localhost:3001"
echo "🌐 前端应用: http://localhost:3003"
echo ""
echo "按 Ctrl+C 停止服务"

# 等待用户中断
trap "kill $BACKEND_PID $FRONTEND_PID; exit" INT
wait
EOF

chmod +x start-prod.sh

echo ""
echo "🎉 项目设置完成！"
echo ""
echo "📋 下一步操作："
echo "1. 编辑环境变量文件："
echo "   - frontend/.env"
echo "   - backend/.env"
echo ""
echo "2. 启动开发环境："
echo "   ./start-dev.sh"
echo ""
echo "3. 或使用Docker启动："
echo "   docker-compose up -d"
echo ""
echo "4. 部署智能合约："
echo "   cd backend && npx hardhat run scripts/deploy.js --network sepolia"
echo ""
echo "📚 更多信息请查看文档："
echo "   - docs/API.md"
echo "   - docs/DEPLOYMENT.md"
echo ""
echo "🆘 如有问题，请查看日志或联系技术支持"
