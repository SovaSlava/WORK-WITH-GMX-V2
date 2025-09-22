// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;


import {IERC20} from "./interfaces/IERC20.sol";
import {IExchangeRouter} from "./interfaces/IExchangeRouter.sol";
import {Order} from "./types/Order.sol";
import {IBaseOrderUtils} from "./types/IBaseOrderUtils.sol";
import {Oracle} from "./lib/Oracle.sol";
import "./Constants.sol";

contract TakeProfitAndStopLoss {
    IERC20 constant weth = IERC20(WETH);
    IERC20 constant usdc = IERC20(USDC);
    IExchangeRouter constant exchangeRouter = IExchangeRouter(EXCHANGE_ROUTER);
    Oracle immutable oracle;

    constructor(address _oracle) {
        oracle = Oracle(_oracle);
    }

    receive() external payable {}

    function createTakeProfitAndStopLossOrders(
        uint256 leverage,
        uint256 usdcAmount
    ) external payable returns (bytes32[] memory keys) {
        keys = new bytes32[](3);
        uint256 executionFee = 0.1 * 1e18;
        usdc.transferFrom(msg.sender, address(this), usdcAmount);

        exchangeRouter.sendWnt{value: executionFee}(ORDER_VAULT, executionFee);

        usdc.approve(ROUTER, usdcAmount);
        exchangeRouter.sendTokens(USDC, ORDER_VAULT, usdcAmount);

        uint256 usdcPrice = oracle.getPrice(CHAINLINK_USDC_USD);
        uint256 ethPrice = oracle.getPrice(CHAINLINK_ETH_USD);
        // 1 USD = 1e30
        uint256 sizeDeltaUsd = leverage * usdcAmount * usdcPrice * 1e16;

        IBaseOrderUtils.CreateOrderParams memory longOrderParams;
        longOrderParams.addresses.receiver = address(this);
        longOrderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;
        longOrderParams.addresses.initialCollateralToken = USDC;
        longOrderParams.numbers.sizeDeltaUsd = sizeDeltaUsd;
        longOrderParams.numbers.acceptablePrice = ethPrice * 1e4 * 101 / 100;
        longOrderParams.numbers.executionFee = executionFee;
        longOrderParams.orderType = Order.OrderType.MarketIncrease;
        longOrderParams.decreasePositionSwapType = Order.DecreasePositionSwapType.NoSwap;
        longOrderParams.isLong = true;


        keys[0] = exchangeRouter.createOrder(longOrderParams);

        exchangeRouter.sendWnt{value: executionFee}({
            receiver: ORDER_VAULT,
            amount: executionFee
        });


        // Create a stop loss for 90% of current ETH price
        IBaseOrderUtils.CreateOrderParams memory stopLossOrderParams;
        stopLossOrderParams.addresses.receiver = address(this);
        stopLossOrderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;
        stopLossOrderParams.addresses.initialCollateralToken = USDC;
        stopLossOrderParams.numbers.sizeDeltaUsd = sizeDeltaUsd;
        stopLossOrderParams.numbers.initialCollateralDeltaAmount = usdcAmount;
        stopLossOrderParams.numbers.triggerPrice = ethPrice * 1e4 * 90 / 100;
        stopLossOrderParams.numbers.executionFee = executionFee;
        stopLossOrderParams.numbers.validFromTime = block.timestamp;
        stopLossOrderParams.orderType = Order.OrderType.StopLossDecrease;
        stopLossOrderParams.decreasePositionSwapType = Order.DecreasePositionSwapType.NoSwap;
        stopLossOrderParams.isLong = true;

        keys[1] = exchangeRouter.createOrder(stopLossOrderParams);


        exchangeRouter.sendWnt{value: executionFee}({
            receiver: ORDER_VAULT,
            amount: executionFee
        });

        IBaseOrderUtils.CreateOrderParams memory takeProfitOrderParams;
        takeProfitOrderParams.addresses.receiver = address(this);
        takeProfitOrderParams.addresses.market = GM_TOKEN_ETH_WETH_USDC;
        takeProfitOrderParams.addresses.initialCollateralToken = USDC;
        takeProfitOrderParams.numbers.sizeDeltaUsd = sizeDeltaUsd;
        takeProfitOrderParams.numbers.initialCollateralDeltaAmount = usdcAmount;
        takeProfitOrderParams.numbers.triggerPrice = ethPrice * 1e4 * 110 / 100;
        takeProfitOrderParams.numbers.acceptablePrice = ethPrice * 1e4 * 99 / 100;
        takeProfitOrderParams.numbers.executionFee = executionFee;
        takeProfitOrderParams.numbers.validFromTime = block.timestamp;
        takeProfitOrderParams.orderType = Order.OrderType.LimitDecrease;
        takeProfitOrderParams.decreasePositionSwapType = Order.DecreasePositionSwapType.SwapPnlTokenToCollateralToken;
        takeProfitOrderParams.isLong = true;
        takeProfitOrderParams.autoCancel = true;



        // Create an order to take profit above 110% of current price
        keys[2] = exchangeRouter.createOrder(takeProfitOrderParams);
    }
}
