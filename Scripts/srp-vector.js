#!/usr/bin/env node
// Generates the golden SRP vector used by Tests/StoryDockCoreTests/SRPTests.swift.
//
// Uses the reference implementation amazon-cognito-identity-js (read-only) with
// fixed inputs instead of randomness: smallA, serverB, salt, secretBlock and the
// clock are all pinned, so the output is deterministic.
//
// Dummy username and dummy passwords only. Never put real credentials here.
//
// Run (from the package root): node Scripts/srp-vector.js
'use strict';

const path = require('path');
const LIB = path.resolve(
	__dirname,
	'../../node_modules/amazon-cognito-identity-js/lib'
);

const AuthenticationHelper = require(path.join(LIB, 'AuthenticationHelper.js')).default;
const BigInteger = require(path.join(LIB, 'BigInteger.js')).default;
const DateHelper = require(path.join(LIB, 'DateHelper.js')).default;
const { Sha256 } = require(
	path.resolve(__dirname, '../../node_modules/@aws-crypto/sha256-js')
);
const { Buffer } = require('buffer');

const USER_POOL_ID = 'eu-west-3_55n00IVB6';
const POOL_NAME = USER_POOL_ID.split('_')[1];
const USERNAME = 'test.user@example.com';

// Fixed inputs. smallA is 128 bytes like the library's random one.
const SMALL_A_HEX =
	'1f2e3d4c5b6a79881f2e3d4c5b6a79881f2e3d4c5b6a79881f2e3d4c5b6a7988' +
	'a0b1c2d3e4f5061728394a5b6c7d8e9fa0b1c2d3e4f5061728394a5b6c7d8e9f' +
	'0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef' +
	'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210';
// Server private value, used only to build a realistic serverB = k*v + g^b.
// Here we take serverB = g^b mod N (any value in (0, N) is a valid test input).
const SMALL_B_HEX = 'c0ffee00112233445566778899aabbccddeeff00112233445566778899aabbcc';
// Salt with the most significant bit set, so padHex prepends "00".
const SALT_HEX = 'a1b2c3d4e5f60718293a4b5c6d7e8f90';
const SECRET_BLOCK_B64 = Buffer.from(
	'dummy-secret-block-for-tests-0123456789',
	'utf8'
).toString('base64');
// Day 5 is single digit: the library formats it without padding.
const FIXED_EPOCH_MS = Date.UTC(2026, 2, 5, 7, 8, 9); // Thu Mar 5 07:08:09 UTC 2026

function timestampAt(epochMs) {
	const RealDate = global.Date;
	class FixedDate extends RealDate {
		constructor(...args) {
			if (args.length === 0) super(epochMs);
			else super(...args);
		}
	}
	global.Date = FixedDate;
	try {
		return new DateHelper().getNowString();
	} finally {
		global.Date = RealDate;
	}
}

function vector(password) {
	const helper = new AuthenticationHelper(POOL_NAME);
	// Replace the random a with the fixed one and recompute A.
	helper.smallAValue = new BigInteger(SMALL_A_HEX, 16);
	helper.largeAValue = undefined;
	let largeA;
	helper.getLargeAValue((err, A) => {
		if (err) throw err;
		largeA = A;
	});

	let serverB;
	helper.g.modPow(new BigInteger(SMALL_B_HEX, 16), helper.N, (err, B) => {
		if (err) throw err;
		serverB = B;
	});

	const salt = new BigInteger(SALT_HEX, 16);
	let hkdf;
	helper.getPasswordAuthenticationKey(USERNAME, password, serverB, salt, (err, key) => {
		if (err) throw err;
		hkdf = key;
	});

	const timestamp = timestampAt(FIXED_EPOCH_MS);

	// Same as CognitoUser.authenticateUserDefaultAuth.
	const concat = Buffer.concat([
		Buffer.from(POOL_NAME, 'utf8'),
		Buffer.from(USERNAME, 'utf8'),
		Buffer.from(SECRET_BLOCK_B64, 'base64'),
		Buffer.from(timestamp, 'utf8'),
	]);
	const mac = new Sha256(hkdf);
	mac.update(concat);
	const signature = Buffer.from(mac.digestSync()).toString('base64');

	return {
		largeA: largeA.toString(16),
		serverB: serverB.toString(16),
		hkdf: Buffer.from(hkdf).toString('hex'),
		timestamp,
		signature,
	};
}

const plain = vector('DummyPassw0rd!');
const special = vector('P@ss wörd€ 1');

console.log(`poolName     = ${POOL_NAME}`);
console.log(`username     = ${USERNAME}`);
console.log(`smallA       = ${SMALL_A_HEX}`);
console.log(`serverB      = ${plain.serverB}`);
console.log(`salt         = ${SALT_HEX}`);
console.log(`secretBlock  = ${SECRET_BLOCK_B64}`);
console.log(`epochSeconds = ${FIXED_EPOCH_MS / 1000}`);
console.log(`timestamp    = ${plain.timestamp}`);
console.log(`A            = ${plain.largeA}`);
console.log('');
console.log('password     = DummyPassw0rd!');
console.log(`hkdf         = ${plain.hkdf}`);
console.log(`signature    = ${plain.signature}`);
console.log('');
console.log('password     = P@ss wörd€ 1');
console.log(`hkdf         = ${special.hkdf}`);
console.log(`signature    = ${special.signature}`);

// Extra timestamp samples (two-digit day, midnight) for the formatter test.
for (const ms of [Date.UTC(2026, 11, 13, 0, 0, 0), Date.UTC(2025, 9, 31, 23, 59, 59)]) {
	console.log(`timestampAt(${ms / 1000}) = ${timestampAt(ms)}`);
}
