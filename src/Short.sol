// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "./interfaces/IERC20.sol";
import {IExchangeRouter} from "./interfaces/IExchangeRouter.sol";
import {IDataStore} from "./interfaces/IDataStore.sol";
import {IReader} from "./interfaces/IReader.sol";
import {Order} from "./types/Order.sol";
import {Position} from "./types/Position.sol";
import {IBaseOrderUtils} from "./types/IBaseOrderUtils.sol";
import {Oracle} from "./lib/Oracle.sol";
import "./Constants.sol";

contract Short {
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
    // Create an order to short ETH with USDC collateral
    function createShortOrder(uint256 leverage, uint256 usdcAmount) external payable returns (bytes32 key) {
        uint256 executionFee = 0.1 * 1e18;
        usdc.transferFrom(msg.sender, address(this), usdcAmount);

        exchangeRouter.sendWnt{value: executionFee}(ORDER_VAULT, executionFee);

        // Send USDC to the order vault
        usdc.approve(ROUTER, usdcAmount);
        exchangeRouter.sendTokens(USDC, ORDER_VAULT, usdcAmount);

        // Create an order to short ETH with USDC collateral
        // 1 USD = 1e8
        uint256 usdcPrice = oracle.getPrice(CHAINLINK_USDC_USD);
        // 1 USD = 1e30
        uint256 sizeDeltaUsd = leverage * usdcAmount * usdcPrice * 1e16;
        // increase order:
        uint256 ethPrice = oracle.getPrice(CHAINLINK_ETH_USD);
        uint256 acceptablePrice = ethPrice * 1e4 * 90 / 100;

        IBaseOrderUtils.CreateOrderParams memory orderParams;
        orderParams.addresses.receiver = address(this);
        orderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;
        orderParams.addresses.initialCollateralToken = USDC;
        orderParams.numbers.sizeDeltaUsd = sizeDeltaUsd;
        orderParams.numbers.acceptablePrice = acceptablePrice;
        orderParams.numbers.executionFee = executionFee;
        orderParams.orderType = Order.OrderType.MarketIncrease;
        orderParams.decreasePositionSwapType = Order.DecreasePositionSwapType.NoSwap;

        return exchangeRouter.createOrder(orderParams);
    }

    function getPositionKey() public view returns (bytes32 key) {
        return Position.getPositionKey(address(this), GM_TOKEN_ETH_WETH_USDC, USDC, false);
    }

    function getPosition(bytes32 key) public view returns (Position.Props memory) {
        return reader.getPosition(address(dataStore), key);
    }

    // Create an order to close the short position created by this contract
    function createCloseOrder() external payable returns (bytes32 key) {
        uint256 executionFee = 0.1 * 1e18;

        exchangeRouter.sendWnt{value: executionFee}(ORDER_VAULT, executionFee);

        // Create an order to close the short position
        Position.Props memory position = getPosition(getPositionKey());
        require(position.numbers.sizeInUsd > 0, "position size = 0");

        // decrease order
        uint256 ethPrice = oracle.getPrice(CHAINLINK_ETH_USD);
        uint256 acceptablePrice = ethPrice * 1e4 * 110 / 100;


        IBaseOrderUtils.CreateOrderParams memory closeOrderParams;
        closeOrderParams.addresses.receiver = address(this);
        closeOrderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;
        closeOrderParams.addresses.initialCollateralToken = USDC;
        closeOrderParams.numbers.sizeDeltaUsd = position.numbers.sizeInUsd;
        closeOrderParams.numbers.initialCollateralDeltaAmount = position.numbers.collateralAmount;
        closeOrderParams.numbers.acceptablePrice = acceptablePrice;
        closeOrderParams.numbers.executionFee = executionFee;
        closeOrderParams.orderType = Order.OrderType.MarketDecrease;
        closeOrderParams.decreasePositionSwapType = Order.DecreasePositionSwapType.NoSwap;


        return exchangeRouter.createOrder(closeOrderParams);
    }
}
