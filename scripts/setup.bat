@echo off
setlocal enabledelayedexpansion

echo 🚀 开始设置交易分析DApp项目...

REM 检查Node.js版本
echo 📋 检查Node.js版本...
node --version >nul 2>&1
if errorlevel 1 (
    echo ❌ Node.js未安装，请先安装Node.js 18+
    pause
    exit /b 1
)

for /f "tokens=1 delims=." %%a in ('node --version') do set NODE_VERSION=%%a
set NODE_VERSION=%NODE_VERSION:v=%
if %NODE_VERSION% LSS 18 (
    echo ❌ Node.js版本过低，需要18+，当前版本: 
    node --version
    pause
    exit /b 1
)

echo ✅ Node.js版本检查通过: 
node --version

REM 检查npm版本
echo 📋 检查npm版本...
npm --version >nul 2>&1
if errorlevel 1 (
    echo ❌ npm未安装
    pause
    exit /b 1
)

echo ✅ npm版本: 
npm --version

REM 安装根目录依赖
echo 📦 安装根目录依赖...
call npm install
if errorlevel 1 (
    echo ❌ 根目录依赖安装失败
    pause
    exit /b 1
)

REM 安装前端依赖
echo 📦 安装前端依赖...
cd frontend
call npm install
if errorlevel 1 (
    echo ❌ 前端依赖安装失败
    pause
    exit /b 1
)
cd ..

REM 安装后端依赖
echo 📦 安装后端依赖...
cd backend
call npm install
if errorlevel 1 (
    echo ❌ 后端依赖安装失败
    pause
    exit /b 1
)
cd ..

REM 创建环境变量文件
echo ⚙️ 创建环境变量文件...

REM 前端环境变量
if not exist "frontend\.env" (
    echo 创建前端环境变量文件...
    copy "frontend\env.example" "frontend\.env" >nul
    echo ✅ 前端环境变量文件已创建: frontend\.env
    echo ⚠️  请编辑 frontend\.env 文件并配置必要的环境变量
) else (
    echo ✅ 前端环境变量文件已存在
)

REM 后端环境变量
if not exist "backend\.env" (
    echo 创建后端环境变量文件...
    copy "backend\env.example" "backend\.env" >nul
    echo ✅ 后端环境变量文件已创建: backend\.env
    echo ⚠️  请编辑 backend\.env 文件并配置必要的环境变量
) else (
    echo ✅ 后端环境变量文件已存在
)

REM 创建必要的目录
echo 📁 创建必要的目录...
if not exist "backend\deployments" mkdir "backend\deployments"
if not exist "backend\cache" mkdir "backend\cache"
if not exist "backend\artifacts" mkdir "backend\artifacts"
if not exist "logs" mkdir "logs"

REM 检查Docker（可选）
echo 🐳 检查Docker...
docker --version >nul 2>&1
if errorlevel 1 (
    echo ⚠️  Docker未安装，如需使用Docker部署请先安装
) else (
    echo ✅ Docker已安装: 
    docker --version
    docker-compose --version >nul 2>&1
    if errorlevel 1 (
        echo ⚠️  Docker Compose未安装，如需使用Docker部署请先安装
    ) else (
        echo ✅ Docker Compose已安装: 
        docker-compose --version
    )
)

REM 编译智能合约
echo 🔨 编译智能合约...
cd backend
call npx hardhat compile
if errorlevel 1 (
    echo ❌ 智能合约编译失败
    cd ..
    pause
    exit /b 1
)
cd ..

echo ✅ 智能合约编译完成

REM 运行测试
echo 🧪 运行测试...
cd backend
call npm test
if errorlevel 1 (
    echo ❌ 测试失败
    cd ..
    pause
    exit /b 1
)
cd ..

echo ✅ 测试通过

REM 创建启动脚本
echo 📝 创建启动脚本...

REM 开发环境启动脚本
echo @echo off > start-dev.bat
echo echo 🚀 启动开发环境... >> start-dev.bat
echo. >> start-dev.bat
echo REM 启动后端 >> start-dev.bat
echo start "Backend" cmd /k "cd backend && npm run dev" >> start-dev.bat
echo. >> start-dev.bat
echo REM 等待后端启动 >> start-dev.bat
echo timeout /t 5 /nobreak >nul >> start-dev.bat
echo. >> start-dev.bat
echo REM 启动前端 >> start-dev.bat
echo start "Frontend" cmd /k "cd frontend && npm run dev" >> start-dev.bat
echo. >> start-dev.bat
echo echo ✅ 开发环境已启动 >> start-dev.bat
echo echo 📊 后端API: http://localhost:3001 >> start-dev.bat
echo echo 🌐 前端应用: http://localhost:3003 >> start-dev.bat
echo echo. >> start-dev.bat
echo echo 按任意键停止服务 >> start-dev.bat
echo pause >> start-dev.bat

REM 生产环境启动脚本
echo @echo off > start-prod.bat
echo echo 🚀 启动生产环境... >> start-prod.bat
echo. >> start-prod.bat
echo REM 构建前端 >> start-prod.bat
echo cd frontend >> start-prod.bat
echo call npm run build >> start-prod.bat
echo cd .. >> start-prod.bat
echo. >> start-prod.bat
echo REM 启动后端 >> start-prod.bat
echo start "Backend" cmd /k "cd backend && npm start" >> start-prod.bat
echo. >> start-prod.bat
echo REM 等待后端启动 >> start-prod.bat
echo timeout /t 5 /nobreak >nul >> start-prod.bat
echo. >> start-prod.bat
echo REM 启动前端服务器 >> start-prod.bat
echo start "Frontend" cmd /k "cd frontend && npx serve -s dist -l 3003" >> start-prod.bat
echo. >> start-prod.bat
echo echo ✅ 生产环境已启动 >> start-prod.bat
echo echo 📊 后端API: http://localhost:3001 >> start-prod.bat
echo echo 🌐 前端应用: http://localhost:3003 >> start-prod.bat
echo echo. >> start-prod.bat
echo echo 按任意键停止服务 >> start-prod.bat
echo pause >> start-prod.bat

echo.
echo 🎉 项目设置完成！
echo.
echo 📋 下一步操作：
echo 1. 编辑环境变量文件：
echo    - frontend\.env
echo    - backend\.env
echo.
echo 2. 启动开发环境：
echo    start-dev.bat
echo.
echo 3. 或使用Docker启动：
echo    docker-compose up -d
echo.
echo 4. 部署智能合约：
echo    cd backend && npx hardhat run scripts/deploy.js --network sepolia
echo.
echo 📚 更多信息请查看文档：
echo    - docs\API.md
echo    - docs\DEPLOYMENT.md
echo.
echo 🆘 如有问题，请查看日志或联系技术支持
echo.
pause
