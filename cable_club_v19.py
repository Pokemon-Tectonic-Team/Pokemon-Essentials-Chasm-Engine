import argparse
import configparser
import logging
import os.path
import random
import re
import select
import socket
from collections.abc import Callable
from typing import TYPE_CHECKING, NamedTuple, Protocol, TypeAlias, cast, final

from packaging.version import Version

if TYPE_CHECKING:
    from typing_extensions import override
else:
    # The live server's typing_extensions predates override, and the decorator
    # only matters to the type checker, which gets it from requirements-dev.txt.
    def override(f):
        return f

# This is the v19 version of the server. It is not compatible with earlier versions of the script

HOST = r"0.0.0.0"
PORT = 9998  # Default dev port; deploy_cableclub.ps1 overrides this automatically when deploying with -Live
PBS_DIR = r"./PBS"
LOG_DIR = r"."
RULES_DIR = "./OnlinePresets"
# Aprox. in seconds
RULES_REFRESH_RATE = 60

GAME_VERSION = Version("0.0.1")
POKEMON_MAX_NAME_SIZE = 13
PLAYER_MAX_NAME_SIZE = 15
MAXIMUM_LEVEL = 70
IV_STAT_LIMIT = 31
EV_LIMIT = 50
EV_STAT_LIMIT = 20
# Moves that permanently copy other moves
SKETCH_MOVE_IDS = ["SKETCH"]

# TCP keepalive to prevent NAT/firewall idle-connection drops during long turns.
# Probes start after KEEPALIVE_IDLE seconds of silence and repeat every
# KEEPALIVE_INTERVAL seconds for up to KEEPALIVE_COUNT probes before the OS
# declares the connection dead.
TCP_KEEPALIVE_IDLE = 30
TCP_KEEPALIVE_INTERVAL = 10
TCP_KEEPALIVE_COUNT = 6

# Width of each server-authoritative random value handed to clients for
# :request_random - clients mod each raw value by whatever bound their own
# rand(x) call needs locally, so this just needs to comfortably exceed any x
# used in-battle.
RANDOM_VALUE_BITS = 62

# Most values one :random_batch carries. A client short of more asks again.
MAX_RANDOM_BATCH = 1024

# What the parts of a .rules file look like.
RULE_HEADER_RE = re.compile(r"^\[(.+)\]$")
RULE_INT_ARG_RE = re.compile(r"^-?\d+$")
RULE_FLOAT_ARG_RE = re.compile(r"^-?\d+\.\d+$")
RULE_UINT_RE = re.compile(r"^[0-9]+$")
RULE_STR_ARG_RE = re.compile(r'^"(.*)"$')
RULE_ESCAPE_RE = re.compile(r"\\(.?)", re.DOTALL)
# The keys that hold rule clauses, in the order the client reads them.
RULE_CATEGORY_KEYS = ["PokemonRules", "TeamRules"]

log = logging.getLogger(__name__)


class RandomSource(Protocol):
    def getrandbits(self, k: int, /) -> int: ...


@final
class RandomStream:
    """One pairing's server-authoritative random values, shared by both peers.

    Both clients run the same battle, so they ask for the same values, each at
    its own pace. A request names the battle and the total the client needs in
    it; only the values past what this battle has already issued are generated,
    so each value goes out once, to both peers.
    """

    def __init__(self, rng: RandomSource):
        self.rng = rng
        self.battle = 0
        self.issued = 0

    def values_for(self, battle: int, wanted: int) -> list[int]:
        """The new values a request needs, or none if they were already issued.

        Peers begin a battle only once both have finished the last, so a request
        is for this battle or the next; one for any other gets none.
        """
        if battle not in (self.battle, self.battle + 1):
            return []
        if battle > self.battle:
            self.battle = battle
            self.issued = 0
        count = min(wanted - self.issued, MAX_RANDOM_BATCH)
        if count <= 0:
            return []
        self.issued += count
        return [self.rng.getrandbits(RANDOM_VALUE_BITS) for _ in range(count)]


def enable_keepalive(s: socket.socket):
    s.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    if hasattr(socket, "TCP_KEEPIDLE"):
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPIDLE, TCP_KEEPALIVE_IDLE)
    if hasattr(socket, "TCP_KEEPINTVL"):
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPINTVL, TCP_KEEPALIVE_INTERVAL)
    if hasattr(socket, "TCP_KEEPCNT"):
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPCNT, TCP_KEEPALIVE_COUNT)


class Connecting(NamedTuple):
    pass


class Finding(NamedTuple):
    peer_id: int
    name: str
    id: int
    trainertype: str
    party: list[str]
    win_text: int
    lose_text: int
    plugins: dict[str, str]  # names to versions


class Connected(NamedTuple):
    peer: socket.socket
    random: RandomStream


class State:
    def __init__(self, address: tuple[str, int]):
        self.address: tuple[str, int] = address
        self.state: Connecting | Finding | Connected = Connecting()
        self.send_buffer: bytes = b""
        self.recv_buffer: bytes = b""

    @override
    def __str__(self):
        return f"{self.address[0]}:{self.address[1]}/{type(self.state).__name__.lower()}"


# What Server.handlers calls with each message from a client in a given state.
Handler: TypeAlias = Callable[[socket.socket, State, bytes], None]


class RecordParser:
    def __init__(self, line: str):
        self.fields: list[str] = []
        field = ""
        escape = False
        for c in line:
            if c == "," and not escape:
                self.fields.append(field)
                field = ""
            elif c == "\\" and not escape:
                escape = True
            else:
                field += "\n" if escape and c == "n" else c
                escape = False
        self.fields.append(field)
        self.fields.reverse()

    def bool(self):
        return {"true": True, "false": False}[self.fields.pop()]

    def bool_or_none(self):
        return {"true": True, "false": False, "": None}[self.fields.pop()]

    def int(self):
        return int(self.fields.pop())

    def int_or_none(self):
        field = self.fields.pop()
        if not field:
            return None
        else:
            return int(field)

    def str(self):
        return self.fields.pop()

    def raw_all(self):
        return list(reversed(self.fields))


@final
class RecordWriter:
    def __init__(self):
        self.fields: list[str] = []

    def send_now(self, s: socket.socket):
        line = ",".join(RecordWriter.escape(f) for f in self.fields)
        line += "\n"
        _ = s.send(line.encode("utf8"))

    def send(self, st: State):
        line = ",".join(RecordWriter.escape(f) for f in self.fields)
        line += "\n"
        st.send_buffer += line.encode("utf8")

    # A line break is written as \n, since a record ends at the first one.
    @staticmethod
    def escape(f: str):
        return f.replace("\\", "\\\\").replace(",", "\\,").replace("\n", "\\n")

    # Before int and str: below them, those names in this class body mean the
    # methods, not the builtin types.
    def raw(self, fs: list[str]):
        self.fields.extend(fs)

    def int(self, i: int):
        self.fields.append(str(i))

    def str(self, s: str):
        self.fields.append(s)


@final
class Server:
    def __init__(self, host: str, port: int, pbs_dir: str, rules_dir: str):
        self.valid_party = make_party_validator(pbs_dir)
        self.loop_count = 1
        _, self.rules_files = find_changed_files(rules_dir, {})
        self.rules = load_rules_files(rules_dir, self.rules_files)
        self.host = host
        self.port = port
        self.rules_dir = rules_dir
        self.clients: dict[socket.socket, State] = {}
        self.handlers: dict[type[Connecting | Finding | Connected], Handler] = {
            Connecting: self.handle_connecting,
            Finding: self.handle_finding,
            Connected: self.handle_connected,
        }

    def run(self):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            listener.bind((self.host, self.port))
            log.info("Started Server on %s:%d", self.host, self.port)
            listener.listen()
            while True:
                try:
                    self.loop(listener)
                except KeyboardInterrupt:
                    log.info("Stopping Server")
                    break

    def loop(self, listener: socket.socket):
        if (self.loop_count % RULES_REFRESH_RATE) == 0:
            reload_rules, rule_files = find_changed_files(self.rules_dir, self.rules_files)
            if reload_rules:
                self.rules_files = rule_files
                self.rules = load_rules_files(self.rules_dir, self.rules_files, self.rules)
            self.loop_count = 0
        self.loop_count += 1
        reads = list(self.clients)
        reads.append(listener)
        writes = [s for s, st in self.clients.items() if st.send_buffer]
        readable, writeable, errors = select.select(reads, writes, reads, 1.0)
        for s in errors:
            if s is listener:
                raise OSError("error on listening socket")
            else:
                self.disconnect(s)

        # Disconnecting a client disconnects its peer too, so a socket select returned
        # may no longer be a client by the time its turn comes.
        for s in writeable:
            st = self.clients.get(s)
            if st is None:
                continue
            try:
                n = s.send(st.send_buffer)
            except Exception as e:  # noqa: BLE001 - any failed send drops that client, not the server
                self.disconnect(s, str(e))
            else:
                st.send_buffer = st.send_buffer[n:]

        for s in readable:
            if s is listener:
                # typeshed types this as Any; an AF_INET listener gives (host, port).
                s, address = cast(tuple[socket.socket, tuple[str, int]], listener.accept())
                s.setblocking(False)
                enable_keepalive(s)
                st = self.clients[s] = State(address)
                log.info("%s: connect", st)
            else:
                st = self.clients.get(s)
                if st is None:
                    continue
                try:
                    recvd = s.recv(4096)
                except OSError as e:
                    self.disconnect(s, str(e))
                else:
                    if recvd:
                        # The last piece has no newline yet; buffer it.
                        *messages, st.recv_buffer = (st.recv_buffer + recvd).split(b"\n")
                        for message in messages:
                            try:
                                self.handlers[type(st.state)](s, st, message)
                            except Exception as e:
                                log.exception("Server Error", exc_info=e)
                                self.disconnect(s, "server error")
                    else:
                        # Zero-length read from a non-blocking socket is
                        # a disconnect.
                        self.disconnect(s, "client disconnected")

    def connect(self, s: socket.socket, s_: socket.socket):
        connections = [(0, s_, s), (1, s, s_)]
        for number, own, peer in connections:
            st = self.clients[own]
            st_ = self.clients[peer]
            assert isinstance(st_.state, Finding)  # only Finding clients are paired
            writer = RecordWriter()
            writer.str("found")
            writer.int(number)
            writer.str(st_.state.name)
            writer.str(st_.state.trainertype)
            writer.int(st_.state.win_text)
            writer.int(st_.state.lose_text)
            writer.raw(st_.state.party)
            self.write_server_rules(writer)
            writer.send(st)

        # One random stream per pairing, shared by both peers' Connected state, for
        # every battle the pairing plays (see handle_request_random).
        stream = RandomStream(random.Random())
        for _, own, peer in connections:
            st = self.clients[own]
            st.state = Connected(peer, stream)

        for _, own, peer in connections:
            st = self.clients[own]
            st_ = self.clients[peer]
            log.info("%s: connected to %s", st, st_)

    def disconnect(self, s: socket.socket, reason: str = "unknown error", details: list[str] | None = None):
        st = self.clients.pop(s, None)
        if st is None:
            return
        try:
            writer = RecordWriter()
            writer.str("disconnect")
            writer.str(reason)
            if details:
                for detail in details:
                    writer.str(detail)
            writer.send_now(s)
            s.close()
        except Exception:  # noqa: BLE001, S110 - the goodbye is best effort
            pass
        log.info("%s: disconnected (%s)", st, reason)
        if isinstance(st.state, Connected):
            self.disconnect(st.state.peer, "peer disconnected")

    # Connecting, validate the party, and connect to peer if possible.
    def handle_connecting(self, s: socket.socket, st: State, message: bytes):
        record = RecordParser(message.decode("utf8"))
        if record.str() != "find":
            self.disconnect(s, "bad assert")
        else:
            version = record.str()
            if not Version(version) >= GAME_VERSION:
                self.disconnect(s, "invalid version")
            else:
                plugins = {record.str(): record.str() for _ in range(record.int())}
                peer_id = record.int()
                name = record.str()
                id = record.int()
                ttype = record.str()
                win_text = record.int()
                lose_text = record.int()
                party = record.raw_all()
                log.debug(
                    "%s: Trainer %s, id %d (%#x) -> Searching %d",
                    st,
                    name,
                    public_id(id),
                    id,
                    peer_id,
                )
                party_errors = self.valid_party(record)
                if party_errors:
                    self.disconnect(s, "invalid party", party_errors)
                else:
                    st.state = Finding(peer_id, name, id, ttype, party, win_text, lose_text, plugins)
                    # Is the peer already waiting?
                    candidates = [
                        (s_, st_.state.plugins)
                        for s_, st_ in self.clients.items()
                        if st is not st_
                        and isinstance(st_.state, Finding)
                        and public_id(st_.state.id) == peer_id
                        and st_.state.peer_id == public_id(id)
                    ]
                    if candidates:
                        peer, peer_plugins = candidates[0]
                        if plugins != peer_plugins:
                            self.disconnect(s, "different plugins", plugin_differences(plugins, peer_plugins))
                            self.disconnect(peer, "different plugins", plugin_differences(peer_plugins, plugins))
                            return
                        self.connect(s, peer)
                        for s_, _ in candidates[1:]:
                            self.disconnect(s_, "peer already connected")

    # Finding, simply ignore messages until the peer connects.
    def handle_finding(self, _s: socket.socket, st: State, _message: bytes):
        log.info("%s: message dropped (no peer)", st)

    # Connected, simply forward messages to the peer - except :request_random,
    # which the server answers itself (see handle_request_random).
    def handle_connected(self, _s: socket.socket, st: State, message: bytes):
        assert isinstance(st.state, Connected)  # self.handlers dispatches on the state's type
        if message.split(b",", 1)[0] == b"request_random":
            self.handle_request_random(st, message)
            return
        st_ = self.clients.get(st.state.peer)
        if st_:
            st_.send_buffer += message + b"\n"
        else:
            log.info("%s: message dropped (no peer)", st)

    # Sends the values a :request_random needs to both peers as one :random_batch,
    # so neither client is the source of truth for a roll and both read the same
    # values in the same order. A request the peer's has already covered sends
    # nothing: its values are on their way.
    def handle_request_random(self, st: State, message: bytes):
        record = RecordParser(message.decode("utf8"))
        assert record.str() == "request_random"
        assert isinstance(st.state, Connected)  # only handle_connected calls this
        battle = record.int()
        wanted = record.int()
        values = st.state.random.values_for(battle, wanted)
        if not values:
            return
        writer = RecordWriter()
        writer.str("random_batch")
        writer.int(battle)
        writer.int(len(values))
        writer.raw([str(v) for v in values])
        writer.send(st)
        st_ = self.clients.get(st.state.peer)
        if st_:
            writer.send(st_)
        else:
            log.info("%s: message dropped (no peer)", st)

    def write_server_rules(self, writer: RecordWriter):
        writer.int(len(self.rules))
        for r in self.rules.values():
            writer.raw(r)


def public_id(id_: int) -> int:
    return id_ & 0xFFFF


def plugin_differences(own: dict[str, str], peer: dict[str, str]) -> list[str]:
    """How a player's plugins differ from their peer's, worded for that player."""
    differences: list[str] = []
    for name in sorted(own.keys() | peer.keys()):
        if name not in peer:
            differences.append(f"Only you have {name}")
        elif name not in own:
            differences.append(f"Only the other trainer has {name}")
        elif own[name] != peer[name]:
            versions = f"you have version {own[name] or 'unknown'}, they have {peer[name] or 'unknown'}"
            differences.append(f"{name}: {versions}")
    return differences


class Pokemon(NamedTuple):
    genders: set[int]
    abilities: set[str]
    moves: set[str]
    forms: set[int] | None  # None: any form is allowed


def make_party_validator(pbs_dir: str):
    ability_syms: set[str] = set()
    move_syms: set[str] = set()
    item_syms: set[str] = set()
    pokemon_by_name: dict[str, Pokemon] = {}

    with open(os.path.join(pbs_dir, r"abilities.txt"), "r", encoding="utf-8-sig") as abilities_pbs:
        abilities_pbs_ = configparser.ConfigParser()
        abilities_pbs_.read_file(abilities_pbs)
        ability_syms.update(abilities_pbs_.sections())

    with open(os.path.join(pbs_dir, r"abilities_new.txt"), "r", encoding="utf-8-sig") as abilities_pbs:
        abilities_pbs_ = configparser.ConfigParser()
        abilities_pbs_.read_file(abilities_pbs)
        ability_syms.update(abilities_pbs_.sections())

    with open(os.path.join(pbs_dir, r"moves.txt"), "r", encoding="utf-8-sig") as moves_pbs:
        moves_pbs_ = configparser.ConfigParser()
        moves_pbs_.read_file(moves_pbs)
        move_syms.update(moves_pbs_.sections())

    with open(os.path.join(pbs_dir, r"moves_new.txt"), "r", encoding="utf-8-sig") as moves_pbs:
        moves_pbs_ = configparser.ConfigParser()
        moves_pbs_.read_file(moves_pbs)
        move_syms.update(moves_pbs_.sections())

    with open(os.path.join(pbs_dir, r"moves_primeval.txt"), "r", encoding="utf-8-sig") as moves_pbs:
        moves_pbs_ = configparser.ConfigParser()
        moves_pbs_.read_file(moves_pbs)
        move_syms.update(moves_pbs_.sections())

    with open(os.path.join(pbs_dir, r"items.txt"), "r", encoding="utf-8-sig") as items_pbs:
        items_pbs_ = configparser.ConfigParser()
        items_pbs_.read_file(items_pbs)
        item_syms.update(items_pbs_.sections())

    with open(os.path.join(pbs_dir, r"pokemon_server.txt"), "r", encoding="utf-8-sig") as pokemon_pbs:
        pokemon_pbs_ = configparser.ConfigParser()
        pokemon_pbs_.read_file(pokemon_pbs)
        for section in pokemon_pbs_.sections():
            species = pokemon_pbs_[section]
            forms = {int(f) for f in species["forms"].split(",") if f} if "forms" in species else None
            genders = {
                "AlwaysMale": {0},
                "AlwaysFemale": {1},
                "Genderless": {2},
            }.get(species["gender_ratio"], {0, 1})
            ability_names = species["abilities"].split(",")
            abilities = {a for a in ability_names if a}
            moves = {m for m in species["moves"].split(",") if m}
            pokemon_by_name[section] = Pokemon(genders, abilities, moves, forms)

    def validate_party(record: RecordParser):
        log.debug("--BEGIN PARTY VALIDATION--")
        errors: list[str] = []
        try:
            for _ in range(record.int()):

                def validate_pokemon():
                    species = record.str()
                    species_ = pokemon_by_name.get(species)
                    if species_ is None:
                        # The rest of an unknown species' record can't be checked.
                        log.debug("invalid species: %s", species)
                        raise ValueError(f"Invalid species: {species}")
                    log.debug("Species: %s", species)
                    level = record.int()
                    if not (1 <= level <= MAXIMUM_LEVEL):
                        log.debug("invalid level: %d", level)
                        errors.append(f"{species} | Invalid level: {level}")
                    _personal_id = record.int()
                    owner_id = record.int()
                    if owner_id & ~0xFFFFFFFF:
                        log.debug("invalid owner id: %d", owner_id)
                        errors.append(f"{species} | Invalid owner id: {owner_id}")
                    owner_name = record.str()
                    if not (len(owner_name) <= PLAYER_MAX_NAME_SIZE):
                        log.debug("invalid owner name: %s", owner_name)
                        errors.append(f"{species} | Invalid owner name: {owner_name}")
                    owner_gender = record.int()
                    if owner_gender not in {0, 1, 2}:
                        log.debug("invalid owner gender: %d", owner_gender)
                        errors.append(f"{species} | Invalid owner gender: {owner_gender}")
                    _exp = record.int()
                    # TODO: validate exp.
                    form = record.int()
                    if species_.forms is not None and form not in species_.forms:
                        log.debug("invalid form: %d", form)
                        errors.append(f"{species} | Invalid form: {form}")
                    item1 = record.str()
                    if item1 and item1 not in item_syms:
                        log.debug("invalid item id: %s", item1)
                        errors.append(f"{species} | Invalid item: {item1}")
                    item2 = record.str()
                    if item2 and item2 not in item_syms:
                        log.debug("invalid item id: %s", item2)
                        errors.append(f"{species} | Invalid item: {item2}")
                    _item_type = record.str()  # don't need to validate but do need to read for data alignment
                    can_use_sketch = not set(SKETCH_MOVE_IDS).isdisjoint(species_.moves)
                    for _ in range(record.int()):
                        move = record.str()
                        if move:
                            if can_use_sketch and move not in move_syms:
                                log.debug("invalid move id (Sketched): %s", move)
                                errors.append(f"{species} | Invalid move (Sketched): {move}")
                            elif move not in species_.moves and not can_use_sketch:
                                log.debug("invalid move id: %s", move)
                                errors.append(f"{species} | Invalid move: {move}")
                    for _ in range(record.int()):
                        move = record.str()
                        # Skip checking initial moves, since as long as the current moveset is legal
                        # we don't care that much if it's hacked in. However, we still need to
                        # read in the moves (above line) to keep things in sync
                        # if move:
                        #     if can_use_sketch and move not in move_syms:
                        #         log.debug(
                        #             "invalid first move id (Sketched): %s", move
                        #         )
                        #         errors.append("invalid first move (Sketched)")
                        #     elif move not in species_.moves and not can_use_sketch:
                        #         log.debug("invalid first move id: %s", move)
                        #         errors.append("invalid first move")
                    gender = record.int()
                    if gender not in species_.genders:
                        log.debug("invalid gender: %d", gender)
                        errors.append(f"{species} | Invalid gender: {gender}")
                    _shiny = record.bool_or_none()
                    ability = record.str()
                    # stricter check
                    if ability and ability not in species_.abilities:
                        log.debug("invalid ability strict: %s", ability)
                        errors.append(f"{species} | Invalid ability (strict): {ability}")
                    if ability and ability not in ability_syms:
                        log.debug("invalid ability: %s", ability)
                        errors.append(f"{species} | Invalid ability: {ability}")
                    _ability_index = record.int_or_none()  # so hidden abils are properly inherited
                    _nature_id = record.str()
                    _nature_stats_id = record.str()
                    ev_sum = 0
                    attack_ev = 0
                    for i in range(6):
                        ev = record.int()
                        if i == 1:
                            attack_ev = ev
                        if not (0 <= ev <= EV_STAT_LIMIT):
                            log.debug("invalid EV: %d", ev)
                            errors.append(f"{species} | Invalid SP: {ev}")
                        ev_sum += ev
                    ev_sum -= attack_ev  # dedupe atk + spatk ev
                    if not (0 <= ev_sum <= EV_LIMIT):
                        log.debug("invalid EV sum: %d", ev_sum)
                        errors.append(f"{species} | Invalid SP total: {ev_sum}")
                    happiness = record.int()
                    if not (0 <= happiness <= 255):
                        log.debug("invalid happiness: %d", happiness)
                        errors.append(f"{species} | Invalid happiness: {happiness}")
                    _name = record.str()
                    # if not (len(name) <= POKEMON_MAX_NAME_SIZE):
                    #     log.debug("invalid name: %s", name)
                    #     errors.append("%s | Invalid name: %s", species, name)
                    poke_ball = record.str()
                    if poke_ball and poke_ball not in item_syms:
                        log.debug("invalid pokeball: %s", poke_ball)
                        errors.append(f"{species} | Invalid pokeball: {poke_ball}")
                    _steps_to_hatch = record.int()
                    # obtain data
                    _obtain_mode = record.int()
                    _obtain_map = record.int()
                    _obtain_text = record.str()
                    _obtain_level = record.int()
                    _hatched_map = record.int()
                    # contest stats
                    _cool = record.int()
                    _beauty = record.int()
                    _cute = record.int()
                    _smart = record.int()
                    _tough = record.int()
                    _sheen = record.int()
                    # fused
                    if record.bool():
                        log.debug("Fused Mon")
                        errors.append(f"{species} | Fused Mon")
                        validate_pokemon()
                    log.debug("-------")

                validate_pokemon()
            rest = record.raw_all()
            if rest:
                errors.append(f"remaining data: {', '.join(rest)}")
        except Exception as e:  # noqa: BLE001 - a party that fails to parse is reported as invalid
            errors.append(str(e))
        if errors:
            log.debug("Errors: %s", errors)
        log.debug("--END PARTY VALIDATION--")
        return errors

    return validate_party


def find_changed_files(directory: str, old_files_hash: dict[str, float]):
    """Whether the directory's .rules files changed since old_files_hash, and
    their current modification times keyed by file name.

    Other entries (editor temp files, backups, subfolders) are ignored, as is a
    file deleted while the directory is read.
    """
    if os.path.isdir(directory):
        new_files_hash: dict[str, float] = {}
        with os.scandir(directory) as entries:
            for entry in entries:
                try:
                    if entry.name.endswith(".rules") and entry.is_file():
                        new_files_hash[entry.name] = entry.stat().st_mtime
                except OSError:
                    continue
        changed = old_files_hash.keys() != new_files_hash.keys()
        if not changed:
            for k in old_files_hash.keys() & new_files_hash.keys():
                if old_files_hash[k] != new_files_hash[k]:
                    changed = True
                    break
        if changed:
            log.info("Refreshing Rules due to changes")
            return True, new_files_hash
    return False, old_files_hash


def unescape_rule_text(text: str) -> str:
    r"""Reads the escapes allowed in a ruleset's name, description and quoted
    string arguments: \\ for a backslash and \" for a quote.

    Any other backslash is an error. Mirrors the client's
    CableClub.unescape_rule_text.
    """

    def unescape(match: re.Match[str]) -> str:
        escaped: str = match.group(1)
        if escaped not in ("\\", '"'):
            raise ValueError(f'invalid escape "\\{escaped}" in "{text}"')
        return escaped

    return RULE_ESCAPE_RE.sub(unescape, text)


def split_rule_fields(value: str) -> list[str]:
    """Splits a rule clause at the commas outside quotes: 'Foo,"a,b"' becomes
    ["Foo", '"a,b"'].

    Inside quotes, a backslash keeps the next character from ending the string;
    infer_rule_arg reads the escapes themselves.
    """
    parts: list[str] = []
    current = ""
    in_quotes = False
    escaped = False
    for c in value:
        if escaped:
            escaped = False
        elif c == "\\" and in_quotes:
            escaped = True
        elif c == '"':
            in_quotes = not in_quotes
        elif c == "," and not in_quotes:
            parts.append(current.strip())
            current = ""
            continue
        current += c
    if in_quotes:
        raise ValueError(f'unterminated quote in "{value}"')
    parts.append(current.strip())
    return parts


def infer_rule_arg(value: str) -> tuple[str, str]:
    """The wire type tag and value of a rule clause's argument: digits are an
    "int", or a "float" with a decimal point, true/false a "bool", quoted text a
    "str", and anything else a "sym", such as a species ID.
    """
    value = value.strip()
    if RULE_INT_ARG_RE.match(value):
        return "int", value
    if RULE_FLOAT_ARG_RE.match(value):
        return "float", value
    if value in ("true", "false"):
        return "bool", value
    str_match = RULE_STR_ARG_RE.match(value)
    if str_match:
        return "str", unescape_rule_text(str_match.group(1))
    return "sym", value


def encode_rule_clause(clause: str) -> str:
    """Encodes a clause such as "FixedLevelAdjustment,70" as the client's
    parse_battle_rule expects it: "FixedLevelAdjustment;int;70".
    """
    class_name, *args = split_rule_fields(clause.strip())
    if not re.match(r"^\w+$", class_name):
        raise ValueError(f'invalid rule clause "{clause}"')
    fields = [class_name]
    for arg in args:
        fields.extend(infer_rule_arg(arg))
    return ";".join(fields)


def parse_rule_file(path: str) -> dict[str, list[str]]:
    """Reads a .rules file's "Key = Value" lines into each key's values, one per
    line the key is on, plus "Name" from its "[Name]" header.

    Blank lines and # comments are skipped. Values are raw: compile_rule reads
    their escapes.
    """
    name = None
    data: dict[str, list[str]] = {}
    with open(path, "r", encoding="utf-8-sig") as rule_file:
        for raw_line in rule_file:
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            header_match = RULE_HEADER_RE.match(line)
            if header_match:
                if name:
                    raise ValueError("multiple [Name] headers found")
                name = header_match.group(1)
                continue
            key, sep, value = line.partition("=")
            if not sep:
                raise ValueError(f'invalid line "{line}"')
            data.setdefault(key.strip(), []).append(value.strip())
    if not name:
        raise ValueError("missing [Name] header")
    data["Name"] = [name]
    return data


def required_rule_value(data: dict[str, list[str]], key: str) -> str:
    if not data.get(key):
        raise ValueError(f"missing {key}")
    return data[key][0]


def compile_rule(data: dict[str, list[str]]) -> list[str]:
    """Compiles a parsed .rules file into the fields sent to the client, in the
    order its parse_battle_rule reads them: name, description, team preview,
    min and max party size, level adjustment, battle mode, then the count and
    clauses of the Pokémon rules and of the team rules.
    """
    description = unescape_rule_text(required_rule_value(data, "Description"))
    team_preview = data.get("TeamPreview", ["0"])[0]
    # The client drops the connection at a field that should be a number and isn't.
    if not RULE_UINT_RE.match(team_preview):
        raise ValueError(f'invalid TeamPreview "{team_preview}", expected a number of seconds')
    rule = [unescape_rule_text(data["Name"][0]), description, team_preview]
    party_size = required_rule_value(data, "PartySize")
    min_value, _, max_value = (v.strip() for v in party_size.partition(","))
    if not (
        RULE_UINT_RE.match(min_value)
        and RULE_UINT_RE.match(max_value)
        and int(max_value) >= 1
        and int(min_value) <= int(max_value)
    ):
        raise ValueError(f'invalid PartySize "{party_size}", expected "min,max" with 0 <= min <= max, max >= 1')
    rule.extend((min_value, max_value))
    level_adjustment = data.get("LevelAdjustment", [""])[0]
    battle_mode = data.get("BattleMode", [""])[0].lower()
    rule.extend((encode_rule_clause(level_adjustment) if level_adjustment else "", battle_mode))
    for key in RULE_CATEGORY_KEYS:
        clauses = data.get(key, [])
        rule.append(str(len(clauses)))
        rule.extend(encode_rule_clause(c) for c in clauses)
    return rule


def load_rules_files(
    directory: str, files_hash: dict[str, float], previous_rules: dict[str, list[str]] | None = None
) -> dict[str, list[str]]:
    """Compiles each of the directory's .rules files, keyed by file name.

    A file that can't be read or compiled is logged and skipped, or keeps its
    rule from previous_rules, so a bad edit to a live file doesn't remove it.
    """
    previous_rules = previous_rules or {}
    rules: dict[str, list[str]] = {}
    for f in files_hash:
        try:
            rules[f] = compile_rule(parse_rule_file(os.path.join(directory, f)))
        except (OSError, ValueError) as e:
            if f in previous_rules:
                log.error("Rule file %s is invalid, keeping its previous version: %s", f, e)
                rules[f] = previous_rules[f]
            else:
                log.error("Rule file %s is invalid, skipping it: %s", f, e)
    return rules


class Args(argparse.Namespace):
    """Parsed command-line arguments. Argparse only sets a default for an
    attribute the namespace lacks, so these class values are the defaults."""

    host: str = HOST
    port: int = PORT
    pbs_dir: str = PBS_DIR
    rules_dir: str = RULES_DIR
    log: str = "INFO"


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    _ = parser.add_argument(
        "--host",
        help="The host IP Address to run this server on. Should be 0.0.0.0 for Google Cloud.",
    )
    _ = parser.add_argument("--port", type=int, help="The port the server is listening on.")
    _ = parser.add_argument(
        "--pbs_dir",
        help="The path, relative to the working directory, where the PBS files are located.",
    )
    _ = parser.add_argument(
        "--rules_dir",
        help="The path, relative to the working directory, where the rules files are located.",
    )
    _ = parser.add_argument(
        "--log",
        help="The log level of the server. Logging messages lower than the level are not written.",
    )
    args = parser.parse_args(namespace=Args())
    logging.basicConfig(
        format="%(asctime)s: %(levelname)s: %(message)s",
        filename=os.path.join(LOG_DIR, "server.log"),
        level=args.log.upper(),
    )
    log.info("---------------")
    Server(args.host, args.port, args.pbs_dir, args.rules_dir).run()
    logging.shutdown()
