class_name IrisChannelLink
extends RefCounted
## A connection between two Iris of one scene (IrisChannels): messages, each a Dictionary, over TCP. Objects are neither sent
## nor accepted. Nothing here waits for the other side: what does not fit in the socket stays in `_out`.

## A message or a backlog above this (bytes) closes the connection.
const LARGEST := 32 << 20

var socket: StreamPeerTCP
## Why the link closed ("" while it is open).
var error := ""

var _in := PackedByteArray()
var _out := PackedByteArray()


func _init(peer: StreamPeerTCP) -> void:
	socket = peer
	socket.set_no_delay(true)


func is_open() -> bool:
	return error.is_empty()


func close(reason: String) -> void:
	if error.is_empty():
		error = reason
		socket.disconnect_from_host()


func address() -> String:
	return socket.get_connected_host() if is_open() else ""


func put(message: Dictionary) -> void:
	if not is_open():
		return
	var body := var_to_bytes(message)
	var head := PackedByteArray([0, 0, 0, 0])
	head.encode_u32(0, body.size())
	_out.append_array(head)
	_out.append_array(body)
	flush()


## Sends what is still waiting, as far as the socket takes it.
func flush() -> void:
	while is_open() and not _out.is_empty():
		var sent := socket.put_partial_data(_out)
		if sent[0] != OK:
			close("the connection was lost")
			return
		if sent[1] == 0:
			break
		_out = _out.slice(sent[1])
	if _out.size() > LARGEST:
		close("it does not read what it is sent")


## The messages that arrived, oldest first.
func take() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_open():
		return out
	socket.poll()
	if socket.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		close("the connection was closed")
		return out
	flush()
	var n := socket.get_available_bytes()
	if n > 0:
		var data := socket.get_partial_data(n)
		if data[0] != OK:
			close("the connection was lost")
			return out
		_in.append_array(data[1])
	var at := 0
	while _in.size() - at >= 4:
		var size := _in.decode_u32(at)
		if size > LARGEST:
			close("it sent something that is not from Iris")
			break
		if _in.size() - at - 4 < size:
			break
		var message = bytes_to_var(_in.slice(at + 4, at + 4 + size))
		at += 4 + size
		if message is Dictionary:
			out.append(message)
		else:
			close("it sent something that is not from Iris")
			break
	if at > 0:
		_in = _in.slice(at)
	return out
