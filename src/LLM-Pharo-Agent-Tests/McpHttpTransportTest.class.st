"
Tests of the HTTP transport's replies: a POST that carries a request gets 200 with the JSON-RPC response,
a POST that carries only a notification gets 202 Accepted with no body (MCP Streamable HTTP).
"
Class {
	#name : 'McpHttpTransportTest',
	#superclass : 'TestCase',
	#instVars : [
		'transport'
	],
	#category : 'LLM-Pharo-Agent-Tests',
	#package : 'LLM-Pharo-Agent-Tests'
}

{ #category : 'private' }
McpHttpTransportTest >> post: aBodyString [

	^ transport handleRequest: ((ZnRequest post: 'http://localhost/mcp')
			   entity: (ZnEntity with: aBodyString type: ZnMimeType applicationJson);
			   yourself)
]

{ #category : 'running' }
McpHttpTransportTest >> setUp [

	super setUp.
	transport := McpHttpTransport port: 0 path: '/mcp'.
	"a stand-in for the MCP server: it answers a request (a message with an id) and stays silent on a notification"
	transport messageHandler: [ :body |
		(body includesSubstring: '"id"') ifTrue: [
			transport sendMessage: '{"jsonrpc":"2.0","id":1,"result":{}}' ] ]
]

{ #category : 'tests' }
McpHttpTransportTest >> testANotificationIsAcceptedWithNoBody [

	| response |
	response := self post: '{"jsonrpc":"2.0","method":"notifications/initialized"}'.
	self assert: response code equals: 202.
	self deny: response hasEntity.
	self assert: response contentLength equals: 0
]

{ #category : 'tests' }
McpHttpTransportTest >> testARequestGetsItsResponse [

	| response |
	response := self post: '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'.
	self assert: response code equals: 200.
	self assert: response contentType equals: ZnMimeType applicationJson.
	self assert: response entity string equals: '{"jsonrpc":"2.0","id":1,"result":{}}'
]
