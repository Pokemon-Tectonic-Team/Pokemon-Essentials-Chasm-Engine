import argparse
import collections
import configparser
import csv
import io
import logging
import os.path
import random
import re
import select
import socket

from packaging.version import Version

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

EBDX_INSTALLED = False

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


def enable_keepalive(s):
    s.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    if hasattr(socket, "TCP_KEEPIDLE"):
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPIDLE, TCP_KEEPALIVE_IDLE)
    if hasattr(socket, "TCP_KEEPINTVL"):
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPINTVL, TCP_KEEPALIVE_INTERVAL)
    if hasattr(socket, "TCP_KEEPCNT"):
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPCNT, TCP_KEEPALIVE_COUNT)


class Server:
    def __init__(self, host, port, pbs_dir, rules_dir):
        self.valid_party = make_party_validator(pbs_dir)
        self.loop_count = 1
        _, self.rules_files = find_changed_files(rules_dir, {})
        self.rules = load_rules_files(rules_dir, self.rules_files)
        self.host = host
        self.port = port
        self.rules_dir = rules_dir
        self.socket = None
        self.clients = {}
        self.handlers = {
            Connecting: self.handle_connecting,
            Finding: self.handle_finding,
            Connected: self.handle_connected,
        }

    def run(self):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as self.socket:
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            self.socket.bind((self.host, self.port))
            logging.info("Started Server on %s:%d", self.host, self.port)
            self.socket.listen()
            while True:
                try:
                    self.loop()
                except KeyboardInterrupt:
                    logging.info("Stopping Server")
                    break

    def loop(self):
        if (self.loop_count % RULES_REFRESH_RATE) == 0:
            reload_rules, rule_files = find_changed_files(
                self.rules_dir, self.rules_files
            )
            if reload_rules:
                self.rules_files = rule_files
                self.rules = load_rules_files(
                    self.rules_dir, self.rules_files, self.rules
                )
            self.loop_count = 0
        self.loop_count += 1
        reads = list(self.clients)
        reads.append(self.socket)
        writes = [s for s, st in self.clients.items() if st.send_buffer]
        readable, writeable, errors = select.select(reads, writes, reads, 1.0)
        for s in errors:
            if s is self.socket:
                raise Exception("error on listening socket")
            else:
                self.disconnect(s)

        for s in writeable:
            st = self.clients[s]
            try:
                n = s.send(st.send_buffer)
            except Exception as e:
                self.disconnect(s, e)
            else:
                st.send_buffer = st.send_buffer[n:]

        for s in readable:
            if s is self.socket:
                s, address = self.socket.accept()
                s.setblocking(False)
                enable_keepalive(s)
                st = self.clients[s] = State(address)
                logging.info("%s: connect", st)
            else:
                st = self.clients[s]
                try:
                    recvd = s.recv(4096)
                except ConnectionResetError as e:
                    self.disconnect(s)
                else:
                    if recvd:
                        recv_buffer = st.recv_buffer + recvd
                        while True:
                            message, _, recv_buffer = recv_buffer.partition(b"\n")
                            if not _:
                                # No newline, buffer the partial message.
                                st.recv_buffer = message
                                break
                            else:
                                try:
                                    # Handle the message.
                                    self.handlers[type(st.state)](s, st, message)
                                except Exception as e:
                                    logging.exception("Server Error", exc_info=e)
                                    self.disconnect(s, "server error")
                    else:
                        # Zero-length read from a non-blocking socket is
                        # a disconnect.
                        self.disconnect(s, "client disconnected")

    def connect(self, s, s_):
        connections = [(0, s_, s), (1, s, s_)]
        for number, s, s_ in connections:
            st = self.clients[s]
            st_ = self.clients[s_]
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

        # One PRNG per pairing, shared by reference between both directions' Connected
        # state - server-authoritative RNG for any battle this pairing goes on to play
        # (see handle_connected's :request_random handling).
        rng = random.Random()
        for _, s, s_ in connections:
            st = self.clients[s]
            st.state = Connected(s_, rng)

        for _, s, s_ in connections:
            st = self.clients[s]
            st_ = self.clients[s_]
            logging.info("%s: connected to %s", st, st_)

    def disconnect(self, s, reason="unknown error", details=None):
        try:
            st = self.clients.pop(s)
        except:
            pass
        else:
            try:
                writer = RecordWriter()
                writer.str("disconnect")
                writer.str(reason)
                if details:
                    for detail in details:
                        writer.str(detail)
                writer.send_now(s)
                s.close()
            except Exception:
                pass
            logging.info("%s: disconnected (%s)", st, reason)
            if isinstance(st.state, Connected):
                self.disconnect(st.state.peer, "peer disconnected")

    # Connecting, validate the party, and connect to peer if possible.
    def handle_connecting(self, s, st, message):
        record = RecordParser(message.decode("utf8"))
        if record.str() != "find":
            self.disconnect(s, "bad assert")
        else:
            version = record.str()
            if not Version(version) >= GAME_VERSION:
                self.disconnect(s, "invalid version")
            else:
                peer_id = record.int()
                name = record.str()
                id = record.int()
                ttype = record.str()
                win_text = record.int()
                lose_text = record.int()
                party = record.raw_all()
                logging.debug(
                    "%s: Trainer %s, id %d (%s) -> Searching %d",
                    st,
                    name,
                    public_id(id),
                    hex(id),
                    peer_id,
                )
                party_errors = self.valid_party(record)
                if party_errors:
                    self.disconnect(s, "invalid party", party_errors)
                else:
                    st.state = Finding(
                        peer_id, name, id, ttype, party, win_text, lose_text
                    )
                    # Is the peer already waiting?
                    candidates = [
                        s_
                        for s_, st_ in self.clients.items()
                        if st is not st_
                        and isinstance(st_.state, Finding)
                        and public_id(st_.state.id) == peer_id
                        and st_.state.peer_id == public_id(id)
                    ]
                    if candidates:
                        self.connect(s, candidates[0])
                        for s_ in candidates[1:]:
                            self.disconnect(s_, "peer already connected")

    # Finding, simply ignore messages until the peer connects.
    def handle_finding(self, s, st, message):
        logging.info("%s: message dropped (no peer)", st)

    # Connected, simply forward messages to the peer - except :request_random,
    # which the server answers itself (see handle_request_random).
    def handle_connected(self, s, st, message):
        if message.split(b",", 1)[0] == b"request_random":
            self.handle_request_random(s, st, message)
            return
        st_ = self.clients.get(st.state.peer)
        if st_:
            st_.send_buffer += message + b"\n"
        else:
            logging.info("%s: message dropped (no peer)", st)

    # Generates `count` fresh raw random values from this pairing's shared PRNG and
    # broadcasts them to both peers as one :random_batch message, so neither client
    # is ever the source of truth for a roll and both consume the same value stream
    # in the same order regardless of which one happened to ask for more.
    def handle_request_random(self, s, st, message):
        record = RecordParser(message.decode("utf8"))
        assert record.str() == "request_random"
        count = record.int()
        values = [str(st.state.rng.getrandbits(RANDOM_VALUE_BITS)) for _ in range(count)]
        writer = RecordWriter()
        writer.str("random_batch")
        writer.int(count)
        writer.raw(values)
        writer.send(st)
        st_ = self.clients.get(st.state.peer)
        if st_:
            writer_ = RecordWriter()
            writer_.str("random_batch")
            writer_.int(count)
            writer_.raw(values)
            writer_.send(st_)
        else:
            logging.info("%s: message dropped (no peer)", st)

    def write_server_rules(self, writer):
        writer.int(len(self.rules))
        for r in self.rules.values():
            writer.raw(r)


class State:
    def __init__(self, address):
        self.address = address
        self.state = Connecting()
        self.send_buffer = b""
        self.recv_buffer = b""

    def __str__(self):
        return (
            f"{self.address[0]}:{self.address[1]}/{type(self.state).__name__.lower()}"
        )


Connecting = collections.namedtuple("Connecting", "")
Finding = collections.namedtuple(
    "Finding", "peer_id name id trainertype party win_text lose_text"
)
Connected = collections.namedtuple("Connected", "peer rng")


class RecordParser:
    def __init__(self, line):
        self.fields = []
        field = ""
        escape = False
        for c in line:
            if c == "," and not escape:
                self.fields.append(field)
                field = ""
            elif c == "\\" and not escape:
                escape = True
            else:
                field += c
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


def public_id(id_):
    return id_ & 0xFFFF


class RecordWriter:
    def __init__(self):
        self.fields = []

    def send_now(self, s):
        line = ",".join(RecordWriter.escape(f) for f in self.fields)
        line += "\n"
        s.send(line.encode("utf8"))

    def send(self, st):
        line = ",".join(RecordWriter.escape(f) for f in self.fields)
        line += "\n"
        st.send_buffer += line.encode("utf8")

    @staticmethod
    def escape(f):
        return f.replace("\\", "\\\\").replace(",", "\\,")

    def int(self, i):
        self.fields.append(str(i))

    def str(self, s):
        self.fields.append(s)

    def raw(self, fs):
        self.fields.extend(fs)


Pokemon = collections.namedtuple("Pokemon", "genders abilities moves forms")


class Universe:
    def __contains__(self, item):
        return True


def make_party_validator(pbs_dir):
    ability_syms = set()
    move_syms = set()
    item_syms = set()
    pokemon_by_name = {}

    with io.open(
        os.path.join(pbs_dir, r"abilities.txt"), "r", encoding="utf-8-sig"
    ) as abilities_pbs:
        abilities_pbs_ = configparser.ConfigParser()
        abilities_pbs_.read_file(abilities_pbs)
        for internal_id in abilities_pbs_.sections():
            ability_syms.add(internal_id)

    with io.open(
        os.path.join(pbs_dir, r"abilities_new.txt"), "r", encoding="utf-8-sig"
    ) as abilities_pbs:
        abilities_pbs_ = configparser.ConfigParser()
        abilities_pbs_.read_file(abilities_pbs)
        for internal_id in abilities_pbs_.sections():
            ability_syms.add(internal_id)

    with io.open(
        os.path.join(pbs_dir, r"moves.txt"), "r", encoding="utf-8-sig"
    ) as moves_pbs:
        moves_pbs_ = configparser.ConfigParser()
        moves_pbs_.read_file(moves_pbs)
        for internal_id in moves_pbs_.sections():
            move_syms.add(internal_id)

    with io.open(
        os.path.join(pbs_dir, r"moves_new.txt"), "r", encoding="utf-8-sig"
    ) as moves_pbs:
        moves_pbs_ = configparser.ConfigParser()
        moves_pbs_.read_file(moves_pbs)
        for internal_id in moves_pbs_.sections():
            move_syms.add(internal_id)

    with io.open(
        os.path.join(pbs_dir, r"moves_primeval.txt"), "r", encoding="utf-8-sig"
    ) as moves_pbs:
        moves_pbs_ = configparser.ConfigParser()
        moves_pbs_.read_file(moves_pbs)
        for internal_id in moves_pbs_.sections():
            move_syms.add(internal_id)

    with io.open(
        os.path.join(pbs_dir, r"items.txt"), "r", encoding="utf-8-sig"
    ) as items_pbs:
        items_pbs_ = configparser.ConfigParser()
        items_pbs_.read_file(items_pbs)
        for internal_id in items_pbs_.sections():
            item_syms.add(internal_id)

    with io.open(
        os.path.join(pbs_dir, r"pokemon_server.txt"), "r", encoding="utf-8-sig"
    ) as pokemon_pbs:
        pokemon_pbs_ = configparser.ConfigParser()
        pokemon_pbs_.read_file(pokemon_pbs)
        for section in pokemon_pbs_.sections():
            species = pokemon_pbs_[section]
            if "forms" in species:
                forms = {int(f) for f in species["forms"].split(",") if f}
            else:
                forms = Universe()
            genders = {
                "AlwaysMale": {0},
                "AlwaysFemale": {1},
                "Genderless": {2},
            }.get(species["gender_ratio"], {0, 1})
            ability_names = species["abilities"].split(",")
            abilities = {a for a in ability_names if a}
            moves = {m for m in species["moves"].split(",") if m}
            pokemon_by_name[section] = Pokemon(genders, abilities, moves, forms)

    def validate_party(record):
        logging.debug("--BEGIN PARTY VALIDATION--")
        errors = []
        try:
            for _ in range(record.int()):

                def validate_pokemon():
                    species = record.str()
                    species_ = pokemon_by_name.get(species)
                    if species_ is None:
                        logging.debug("invalid species: %s", species)
                        errors.append(f"Invalid species: {species}")
                    logging.debug("Species: %s", species)
                    level = record.int()
                    if not (1 <= level <= MAXIMUM_LEVEL):
                        logging.debug("invalid level: %d", level)
                        errors.append(f"{species} | Invalid level: {level}")
                    personal_id = record.int()
                    owner_id = record.int()
                    if owner_id & ~0xFFFFFFFF:
                        logging.debug("invalid owner id: %d", owner_id)
                        errors.append(f"{species} | Invalid owner id: {owner_id}")
                    owner_name = record.str()
                    if not (len(owner_name) <= PLAYER_MAX_NAME_SIZE):
                        logging.debug("invalid owner name: %s", owner_name)
                        errors.append(f"{species} | Invalid owner name: {owner_name}")
                    owner_gender = record.int()
                    if owner_gender not in {0, 1, 2}:
                        logging.debug("invalid owner gender: %d", owner_gender)
                        errors.append(f"{species} | Invalid owner gender: {owner_gender}")
                    exp = record.int()
                    # TODO: validate exp.
                    form = record.int()
                    if form not in species_.forms:
                        logging.debug("invalid form: %d", form)
                        errors.append(f"{species} | Invalid form: {form}")
                    item1 = record.str()
                    if item1 and item1 not in item_syms:
                        logging.debug("invalid item id: %s", item1)
                        errors.append(f"{species} | Invalid item: {item1}")
                    item2 = record.str()
                    if item2 and item2 not in item_syms:
                        logging.debug("invalid item id: %s", item2)
                        errors.append(f"{species} | Invalid item: {item2}")
                    item_type = (
                        record.str()
                    )  # don't need to validate but do need to read for data alignment
                    can_use_sketch = not set(SKETCH_MOVE_IDS).isdisjoint(species_.moves)
                    for _ in range(record.int()):
                        move = record.str()
                        if move:
                            if can_use_sketch and move not in move_syms:
                                logging.debug("invalid move id (Sketched): %s", move)
                                errors.append(f"{species} | Invalid move (Sketched): {move}")
                            elif move not in species_.moves and not can_use_sketch:
                                logging.debug("invalid move id: %s", move)
                                errors.append(f"{species} | Invalid move: {move}")
                        ppup = record.int()
                        if not (0 <= ppup <= 3):
                            logging.debug("invalid ppup for move id %s: %d", move, ppup)
                            errors.append(f"{species} | Invalid ppup for move {move}: {ppup}")
                    for _ in range(record.int()):
                        move = record.str()
                        # Skip checking initial moves, since as long as the current moveset is legal
                        # we don't care that much if it's hacked in. However, we still need to
                        # read in the moves (above line) to keep things in sync
                        # if move:
                        #     if can_use_sketch and move not in move_syms:
                        #         logging.debug(
                        #             "invalid first move id (Sketched): %s", move
                        #         )
                        #         errors.append("invalid first move (Sketched)")
                        #     elif move not in species_.moves and not can_use_sketch:
                        #         logging.debug("invalid first move id: %s", move)
                        #         errors.append("invalid first move")
                    gender = record.int()
                    if gender not in species_.genders:
                        logging.debug("invalid gender: %d", gender)
                        errors.append(f"{species} | Invalid gender: {gender}")
                    shiny = record.bool_or_none()
                    ability = record.str()
                    # stricter check
                    if ability and ability not in species_.abilities:
                        logging.debug("invalid ability strict: %s", ability)
                        errors.append(f"{species} | Invalid ability (strict): {ability}")
                    if ability and ability not in ability_syms:
                        logging.debug("invalid ability: %s", ability)
                        errors.append(f"{species} | Invalid ability: {ability}")
                    ability_index = (
                        record.int_or_none()
                    )  # so hidden abils are properly inherited
                    nature_id = record.str()
                    nature_stats_id = record.str()
                    ev_sum = 0
                    attack_ev = 0
                    for i in range(6):
                        ev = record.int()
                        if i == 1:
                            attack_ev = ev
                        if not (0 <= ev <= EV_STAT_LIMIT):
                            logging.debug("invalid EV: %d", ev)
                            errors.append(f"{species} | Invalid SP: {ev}")
                        ev_sum += ev
                    ev_sum -= attack_ev  # dedupe atk + spatk ev
                    if not (0 <= ev_sum <= EV_LIMIT):
                        logging.debug("invalid EV sum: %d", ev_sum)
                        errors.append(f"{species} | Invalid SP total: {ev_sum}")
                    happiness = record.int()
                    if not (0 <= happiness <= 255):
                        logging.debug("invalid happiness: %d", happiness)
                        errors.append(f"{species} | Invalid happiness: {happiness}")
                    name = record.str()
                    # if not (len(name) <= POKEMON_MAX_NAME_SIZE):
                    #     logging.debug("invalid name: %s", name)
                    #     errors.append("%s | Invalid name: %s", species, name)
                    poke_ball = record.str()
                    if poke_ball and poke_ball not in item_syms:
                        logging.debug("invalid pokeball: %s", poke_ball)
                        errors.append(f"{species} | Invalid pokeball: {poke_ball}")
                    steps_to_hatch = record.int()
                    # obtain data
                    obtain_mode = record.int()
                    obtain_map = record.int()
                    obtain_text = record.str()
                    obtain_level = record.int()
                    hatched_map = record.int()
                    # contest stats
                    cool = record.int()
                    beauty = record.int()
                    cute = record.int()
                    smart = record.int()
                    tough = record.int()
                    sheen = record.int()
                    # ribbons
                    for _ in range(record.int()):
                        ribbon = record.str()
                        m_item = record.str()
                        m_msg = record.str()
                        m_sender = record.str()
                        m_species1 = record.int_or_none()
                        if m_species1:
                            # [species,gender,shininess,form,shadowness,is egg]
                            m_gender1 = record.int()
                            m_shiny1 = record.bool()
                            m_form1 = record.int()
                            m_shadow1 = record.bool()
                            m_egg1 = record.bool()

                        m_species2 = record.int_or_none()
                        if m_species2:
                            # [species,gender,shininess,form,shadowness,is egg]
                            m_gender2 = record.int()
                            m_shiny2 = record.bool()
                            m_form2 = record.int()
                            m_shadow2 = record.bool()
                            m_egg2 = record.bool()

                        m_species3 = record.int_or_none()
                        if m_species3:
                            # [species,gender,shininess,form,shadowness,is egg]
                            m_gender3 = record.int()
                            m_shiny3 = record.bool()
                            m_form3 = record.int()
                            m_shadow3 = record.bool()
                            m_egg3 = record.bool()
                    # fused
                    if record.bool():
                        logging.debug("Fused Mon")
                        errors.append(f"{species} | Fused Mon")
                        validate_pokemon()
                    if EBDX_INSTALLED:
                        superhue = record.str()
                        if shiny and (superhue == ""):
                            logging.debug("uninitialized supershiny")
                            errors.append(f"{species} | uninitialized supershiny")
                        supervarient = record.bool_or_none()
                    logging.debug("-------")

                validate_pokemon()
            rest = record.raw_all()
            if rest:
                errors.append(f"remaining data: {', '.join(rest)}")
        except Exception as e:
            errors.append(str(e))
        if errors:
            logging.debug("Errors: %s", errors)
        logging.debug("--END PARTY VALIDATION--")
        return errors

    return validate_party


# Returns whether the directory's .rules files changed since old_files_hash,
# and their current modification times keyed by file name. Other entries
# (editor temp files, backups, subfolders) are ignored, as is a file deleted
# while the directory is read.
def find_changed_files(directory, old_files_hash):
    if os.path.isdir(directory):
        new_files_hash = {}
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
            logging.info("Refreshing Rules due to changes")
            return True, new_files_hash
    return False, old_files_hash


RULE_HEADER_RE = re.compile(r"^\[(.+)\]$")
RULE_INT_ARG_RE = re.compile(r"^-?\d+$")
RULE_UINT_RE = re.compile(r"^[0-9]+$")
RULE_STR_ARG_RE = re.compile(r'^"(.*)"$')
RULE_ESCAPE_RE = re.compile(r"\\(.?)", re.DOTALL)
RULE_CATEGORY_KEYS = ["PokemonRules", "TeamRules"]


# Reads the backslash escapes allowed in a ruleset's name, description and
# quoted string arguments: \\ for a backslash and \" for a quote. Any other
# backslash is an error. Mirrors the client's CableClub.unescape_rule_text.
def unescape_rule_text(text):
    def unescape(match):
        escaped = match.group(1)
        if escaped not in ("\\", '"'):
            raise ValueError(f"invalid escape \"\\{escaped}\" in \"{text}\"")
        return escaped
    return RULE_ESCAPE_RE.sub(unescape, text)


# Splits a single rule clause's comma-separated fields (its class name
# followed by any arguments) from the PBS-style rule file format, respecting
# quotes so that a quoted string argument can itself contain a comma (e.g.
# 'Foo,"a,b"' splits into ["Foo", '"a,b"']). Inside quotes, a backslash keeps
# the next character from ending the string; the escapes themselves stay in
# the field for infer_rule_arg to read.
def split_rule_fields(value):
    parts = []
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
        raise ValueError(f"unterminated quote in \"{value}\"")
    parts.append(current.strip())
    return parts


# Infers the wire type tag/value of a single rule clause argument as written
# in a PBS-style rule file: bare digits become "int", "true"/"false" become
# "bool", "quoted text" becomes "str" (escapes read), and anything else
# becomes "sym" (the common case for species/move/item internal names).
def infer_rule_arg(value):
    value = value.strip()
    if RULE_INT_ARG_RE.match(value):
        return "int", value
    if value in ("true", "false"):
        return "bool", value
    str_match = RULE_STR_ARG_RE.match(value)
    if str_match:
        return "str", unescape_rule_text(str_match.group(1))
    return "sym", value


# Encodes a single rule clause, e.g. "NoLegendaryRestriction" or
# "FixedLevelAdjustment,70", into the "ClassName;type;value;..." string the
# Ruby client's network parser expects.
def encode_rule_clause(clause):
    class_name, *args = split_rule_fields(clause.strip())
    if not class_name or not re.match(r"^\w+$", class_name):
        raise ValueError(f"invalid rule clause \"{clause}\"")
    fields = [class_name]
    for arg in args:
        type_tag, value = infer_rule_arg(arg)
        fields.append(type_tag)
        fields.append(value)
    return ";".join(fields)


# Parses a PBS-style Cable Club rule file into a hash of its raw "Key =
# Value" pairs, with the ruleset's display name taken from its "[Name]"
# header. A key may be repeated to give it multiple values (used by the rule
# clause categories below); every key's value is a list of one entry per
# line it appeared on. Blank lines and "#" comments are ignored. Values are
# raw: compile_rule reads their escapes.
def parse_rule_file(path):
    name = None
    data = collections.defaultdict(list)
    with open(path) as rule_file:
        for raw_line in rule_file:
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            header_match = RULE_HEADER_RE.match(line)
            if header_match:
                if name:
                    raise ValueError(f"{path}: multiple [Name] headers found")
                name = header_match.group(1)
                continue
            key, sep, value = line.partition("=")
            if not sep:
                raise ValueError(f"{path}: invalid line \"{line}\"")
            data[key.strip()].append(value.strip())
    if not name:
        raise ValueError(f"{path}: missing [Name] header")
    data["Name"] = [name]
    return data


def required_rule_value(data, key):
    if not data.get(key):
        raise ValueError(f"missing {key}")
    return data[key][0]


# Compiles a parsed rule file's data into the flat field list the network
# protocol expects: name, description, team preview, min/max party size,
# level adjustment, battle mode, then each remaining rule category's count
# followed by its clauses, in the order pokemon/team.
def compile_rule(data):
    description = unescape_rule_text(required_rule_value(data, "Description"))
    rule = [unescape_rule_text(data["Name"][0]), description, data.get("TeamPreview", ["0"])[0]]
    party_size = required_rule_value(data, "PartySize")
    min_value, _, max_value = (v.strip() for v in party_size.partition(","))
    if not (RULE_UINT_RE.match(min_value) and RULE_UINT_RE.match(max_value)
            and 1 <= int(max_value) and int(min_value) <= int(max_value)):
        raise ValueError(f"invalid PartySize \"{party_size}\", expected \"min,max\" with 0 <= min <= max, max >= 1")
    rule.append(min_value)
    rule.append(max_value)
    level_adjustment = data.get("LevelAdjustment", [""])[0]
    rule.append(encode_rule_clause(level_adjustment) if level_adjustment else "")
    battle_mode = data.get("BattleMode", [""])[0]
    rule.append(battle_mode.strip().lower() if battle_mode else "")
    for key in RULE_CATEGORY_KEYS:
        clauses = data.get(key, [])
        rule.append(str(len(clauses)))
        rule.extend(encode_rule_clause(c) for c in clauses)
    return rule


# Loads and compiles every rule file in the directory, keyed by file name. A
# file that can't be read, parsed or compiled is logged and skipped; if it
# compiled in a previous load (a hot reload after it was edited), its last
# good rule is kept instead.
def load_rules_files(directory, files_hash, previous_rules=None):
    previous_rules = previous_rules or {}
    rules = {}
    for f in files_hash:
        try:
            data = parse_rule_file(os.path.join(directory, f))
            rules[f] = compile_rule(data)
        except (OSError, ValueError) as e:
            if f in previous_rules:
                logging.error("Rule file %s is invalid, keeping its previous version: %s", f, e)
                rules[f] = previous_rules[f]
            else:
                logging.error("Rule file %s is invalid, skipping it: %s", f, e)
    return rules


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--host",
        default=HOST,
        help="The host IP Address to run this server on. Should be 0.0.0.0 for Google Cloud.",
    )
    parser.add_argument(
        "--port", default=PORT, help="The port the server is listening on."
    )
    parser.add_argument(
        "--pbs_dir",
        default=PBS_DIR,
        help="The path, relative to the working directory, where the PBS files are located.",
    )
    parser.add_argument(
        "--rules_dir",
        default=RULES_DIR,
        help="The path, relative to the working directory, where the rules files are located.",
    )
    parser.add_argument(
        "--log",
        default="INFO",
        help="The log level of the server. Logging messages lower than the level are not written.",
    )
    args = parser.parse_args()
    loglevel = getattr(logging, args.log.upper())
    if not isinstance(loglevel, int):
        raise ValueError("Invalid log level: %s" % loglevel)
    logging.basicConfig(
        format="%(asctime)s: %(levelname)s: %(message)s",
        filename=os.path.join(LOG_DIR, "server.log"),
        level=loglevel,
    )
    logging.info("---------------")
    Server(args.host, int(args.port), args.pbs_dir, args.rules_dir).run()
    logging.shutdown()
