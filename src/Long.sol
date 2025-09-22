// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;


import {IERC20} from "./interfaces/IERC20.sol";
import {IExchangeRouter} from "./interfaces/IExchangeRouter.sol";
import {IDataStore} from "./interfaces/IDataStore.sol";
import {IReader} from "./interfaces/IReader.sol";
import {Order} from "./types/Order.sol";
import {Position} from "./types/Position.sol";
import {Market} from "./types/Market.sol";
import {MarketUtils} from "./types/MarketUtils.sol";
import {Price} from "./types/Price.sol";
import {IBaseOrderUtils} from "./types/IBaseOrderUtils.sol";
import {Oracle} from "./lib/Oracle.sol";
import "./Constants.sol";

contract Long {
    IERC20 constant weth = IERC20(WETH);
    IERC20 constant usdc = IERC20(USDC);
    IExchangeRouter constant exchangeRouter = IExchangeRouter(EXCHANGE_ROUTER);
    IDataStore constant dataStore = IDataStore(DATA_STORE);
    IReader constant reader = IReader(READER);
    Oracle immutable oracle;

    constructor(address _oracle) {
        oracle = Oracle(_oracle);
    }

    receive() external payable {}

    function createLongOrder(uint256 leverage, uint256 wethAmount) external payable returns (bytes32 key) {
        uint256 executionFee = 0.1 * 1e18;
        weth.transferFrom(msg.sender, address(this), wethAmount);

        // Send execution fee to the order vault
        exchangeRouter.sendWnt{value: executionFee}(ORDER_VAULT, executionFee);
        // Send WETH to the order vault
        weth.approve(ROUTER, wethAmount);
        exchangeRouter.sendTokens(address(weth), ORDER_VAULT, wethAmount);
        // Create an order
        uint256 ethPrice = oracle.getPrice(CHAINLINK_ETH_USD);
        uint256 sizeDeltaUsd = leverage * wethAmount * ethPrice * 1e4;

        uint256 acceptablePrice = ethPrice * 1e4 * 101 / 100;


        IBaseOrderUtils.CreateOrderParams memory orderParams;
        
        
        orderParams.isLong = true;
        orderParams.orderType = Order.OrderType.MarketIncrease;

        orderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;
        orderParams.addresses.initialCollateralToken = WETH;
        orderParams.addresses.receiver = address(this);

        orderParams.numbers.executionFee = executionFee;
        orderParams.numbers.sizeDeltaUsd = sizeDeltaUsd;
        orderParams.numbers.acceptablePrice = acceptablePrice;

        orderParams.shouldUnwrapNativeToken = false;

        key = exchangeRouter.createOrder(orderParams);
    }

       function getPositionKey() public view returns (bytes32 key) { 
        return Position.getPositionKey({
            account: address(this),
            market: GM_TOKEN_ETH_WETH_USDC,
            collateralToken: WETH,
            isLong: true
        });
    }

    function getPosition(bytes32 key) public view returns (Position.Props memory)
    {
        return reader.getPosition(address(dataStore), key);
    }

    function getPositionPnlUsd(bytes32 key, uint256 ethPrice) external view returns (int256)
    {
        Position.Props memory position = getPosition(key);

        MarketUtils.MarketPrices memory prices = MarketUtils.MarketPrices({
            indexTokenPrice: Price.Props({
                min: ethPrice * 1e30 / (1e8 * 1e18) * 99 / 100,
                max: ethPrice * 1e30 / (1e8 * 1e18) * 101 / 100
            }),
            longTokenPrice: Price.Props({
                min: ethPrice * 1e30 / (1e8 * 1e18) * 99 / 100,
                max: ethPrice * 1e30 / (1e8 * 1e18) * 101 / 100
            }),
            shortTokenPrice: Price.Props({
                min: 1 * 1e30 / 1e6 * 99 / 100,
                max: 1 * 1e30 / 1e6 * 101 / 100
            })
        });

        (int256 pnl, int256 uncappedPnl, uint256 sizeDeltaInTokens) = reader
            .getPositionPnlUsd({
            dataStore: address(dataStore),
            market: Market.Props({
                marketToken: GM_TOKEN_ETH_WETH_USDC,
                indexToken: WETH,
                longToken: WETH,
                shortToken: USDC
            }),
            prices: prices,
            positionKey: key,
            sizeDeltaUsd: position.numbers.sizeInUsd
        });

        return pnl;
    }

    function createCloseOrder() external payable returns (bytes32 key) {
        uint256 executionFee = 0.1 * 1e18;

        Position.Props memory position = getPosition(getPositionKey());
        
        exchangeRouter.sendWnt{value: executionFee}(ORDER_VAULT, executionFee);
        
        uint256 ethPrice = oracle.getPrice(CHAINLINK_ETH_USD);
        uint256 acceptablePrice = ethPrice * 1e4 * 99 / 100;
         
        IBaseOrderUtils.CreateOrderParams memory orderParams;
        orderParams.addresses.receiver = address(this);
        orderParams.addresses.initialCollateralToken = WETH;
        orderParams.isLong = true;
        orderParams.orderType = Order.OrderType.MarketDecrease;
        orderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;

        orderParams.numbers.executionFee = executionFee;
        orderParams.numbers.sizeDeltaUsd = position.numbers.sizeInUsd;
        orderParams.numbers.acceptablePrice = acceptablePrice;
        key = exchangeRouter.createOrder(orderParams);
    }
}
