// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {RevenueSplitter} from "../src/RevenueSplitter.sol";

/// PAYEES=0xA...,0xB...,0xC... SHARES_BPS=5000,3000,2000 \
/// forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $PK --broadcast
contract Deploy is Script {
    function run() external returns (RevenueSplitter splitter) {
        address[] memory payees = vm.envAddress("PAYEES", ",");
        uint256[] memory sharesBps = vm.envUint("SHARES_BPS", ",");

        vm.startBroadcast();
        splitter = new RevenueSplitter(payees, sharesBps);
        vm.stopBroadcast();

        console.log("RevenueSplitter deployed at", address(splitter));
    }
}
