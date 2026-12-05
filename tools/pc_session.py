"""Original-program lifecycle for the read-only tandem presentation bridge.

No menu or mission rules are authored here. Every frame is still executed by
the original. Program changes discard derived geometry before a new attachment.
"""
from pathlib import Path
import struct
try:
    from tools.pc_audio_events import audio_status
    from tools.pc_live_state import active_program
    from tools.pc_render_trace import Collector
    from tools.pc_readiness import ReadinessBark
    from tools.pc_crew_voice import CrewBarks,RadioBarks
    from tools.pc_frontend_text import FrontendText, FrontendSources
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from pc_audio_events import audio_status
    from pc_live_state import active_program
    from pc_render_trace import Collector
    from pc_readiness import ReadinessBark
    from pc_crew_voice import CrewBarks,RadioBarks
    from pc_frontend_text import FrontendText, FrontendSources


def slim_sample(sample):
    """Play's copy of a sample, without allocated-object pools it never draws.

    Play reads only scalar SIM state and, from the paired pass, the drawn
    dynamic actors and presentation effects. Undrawn actors never reach the
    presentation process. Copies only: the collector's packet stays complete.
    """
    result = dict(sample)
    if isinstance(sample.get('state'), dict):
        result['state'] = {k: v for k, v in sample['state'].items() if k != 'world'}
    presentation = sample.get('presentation')
    drawing = presentation.get('draw_pass') if isinstance(presentation, dict) else None
    if isinstance(drawing, dict) and isinstance(drawing.get('world'), dict):
        world = drawing['world']
        # As tolerant as its Godot consumers: a null list or stray entry is skipped.
        drawn = {o.get('pointer') for o in (drawing.get('objects') or [])
                 if isinstance(o, dict) and o.get('dynamic_instance')}
        drawn.discard(None)
        trimmed = {k: world[k] for k in ('window_origin', 'presentation_effects') if k in world}
        trimmed['dynamic'] = [actor for actor in (world.get('dynamic') or [])
                              if isinstance(actor, dict) and actor.get('pointer') in drawn]
        result['presentation'] = dict(presentation, draw_pass=dict(drawing, world=trimmed))
    return result


class PresentationSession:
    def __init__(self, core, reader, shape_bytes, *, trace=True, collector_factory=Collector,
                 loop_diagnostics=False, game_dir=None):
        self.core, self.reader, self.shape_bytes = core, reader, shape_bytes
        self.trace, self.collector_factory = trace, collector_factory
        self.loop_diagnostics = loop_diagnostics
        self.game_dir = Path(game_dir) if game_dir is not None else None
        self.program = None
        self.collector = None
        self.frontend = None
        self.frontend_sources = None
        self.epoch = 0
        self.transitions = []
        self.audio_pending = []
        self.audio_sequence = 0
        self.guided_pending = []
        self.readiness = ReadinessBark()
        self.crew = CrewBarks()
        self.radio = RadioBarks()
        self.audio_state = {"active": False, "enabled": False}
        self._post_ram_frame = (-1, -1)
        self._post_ram = None
        self._paired_video_cache = None

    @staticmethod
    def identity(program):
        return (program['name'],program['psp']) if program else None

    def before_frame(self):
        key = (self.core.frame, getattr(self.core, 'restore_epoch', 0))
        if hasattr(self.core, 'memory_maps') and self._post_ram is not None and self._post_ram_frame == key:
            ram = self._post_ram
        else:
            ram = self.core.conventional_memory()
        program = active_program(ram)
        if self.identity(program) != self.identity(self.program):
            self.close(preserve_frontend=True)
            self.program = program
            self.transitions.append({'frame': self.core.frame, 'program': program})
        if (self.trace and self.collector is None and program and program['name'] == 'SIM'
                and self.reader.locate(ram) == program['load_segment']*16):
            if self.frontend:
                self.frontend.detach(self.core)
                self.frontend=None
            options = {'loop_diagnostics': True} if self.loop_diagnostics else {}
            if self.game_dir is not None:
                options['game_dir'] = self.game_dir
            collector = self.collector_factory(self.reader, history_limit=2, **options)
            collector.attach(self.core, program['load_segment'])
            self.collector = collector
            self.epoch += 1
            self._paired_video_cache = None
        elif self.trace and self.collector is None and self.frontend is None and hasattr(self.core,'core'):
            if self.frontend_sources is None:
                self.frontend_sources = FrontendSources(self.game_dir) if self.game_dir is not None else FrontendSources()
            frontend = FrontendText(self.frontend_sources, game_dir=self.game_dir) if self.game_dir is not None else FrontendText(self.frontend_sources)
            frontend.attach(self.core)
            self.frontend = frontend
            self._paired_video_cache = None
        return ram

    def prepare_checkpoint(self):
        """Settle observer attachment on the RAM a checkpoint captures.

        A resumed worker decides attachment from the restored (post-frame) RAM,
        and the native observer checkpoint refuses a mismatch. Without this, a
        save on the frame that enters or leaves SIM records the previous mode,
        and every load of that slot fails.
        """
        self._post_ram = None
        self._paired_video_cache = None
        self.before_frame()

    def step(self, frames, keys=()):
        native_core = hasattr(self.core, 'memory_maps')
        for _ in range(frames):
            pre_ram = self.before_frame()
            if self.collector and hasattr(self.collector, 'guided'):
                self.collector.guided.before_frame(self.core.frame + 1, self.epoch)
            if native_core:
                self.core.run(1, keys, pre_ram=pre_ram)
            else:
                self.core.run(1, keys)
            if self.collector and self.collector.error: raise self.collector.error
            if self.frontend and self.frontend.error: raise self.frontend.error
            events = self.collector.audio.drain() if self.collector else []
            ram = self.core.conventional_memory()
            if native_core:
                self._post_ram_frame = (self.core.frame, getattr(self.core, 'restore_epoch', 0))
                self._post_ram = ram
            program = active_program(ram)
            verified = (self.collector and self.identity(program) == self.identity(self.program)
                        and self.reader.locate(ram) == program['load_segment']*16)
            self.audio_state = audio_status(ram, program if verified else None)
            presentation = self.collector.paired_video(self.core.last_video) if verified else {}
            self._paired_video_cache = (self.collector, self.collector.paired_video, self.core.last_video, getattr(self.collector, 'presented', None), presentation) if verified else None
            events += self.readiness.advance(self.core.frame, events, presentation, self.audio_state)
            events += self.crew.advance(presentation, self.audio_state)
            events += self.radio.advance(presentation, self.audio_state)
            if self.collector and hasattr(self.collector, 'guided'):
                launches = self.collector.guided.drain()
                if verified and self.audio_state.get('enabled'):
                    if len(self.guided_pending)+len(launches)>4096: raise ValueError('guided launch queue overflow')
                    self.guided_pending.extend(launches)
            for event in events:
                if len(self.audio_pending) >= 4096: raise ValueError('session audio queue overflow')
                self.audio_sequence += 1
                self.audio_pending.append(event | {'id': self.audio_sequence, 'frame': self.core.frame,
                                                   'epoch': self.epoch})

    def drain_audio(self):
        events, self.audio_pending = self.audio_pending, []
        guided, self.guided_pending = self.guided_pending, []
        return {**({'guided_launches': guided} if guided else {}), 'schema': 3, 'frame': self.core.frame, 'epoch': self.epoch,
                'last_id': self.audio_sequence, 'events': events, **self.audio_state}

    def sample(self, *, include_world=True):
        ram = self.core.last_video_ram
        program = active_program(ram)
        state = None
        if program and program['name'] == 'SIM' and self.reader.locate(ram) == program['load_segment']*16:
            state = self.reader.read(ram) if include_world else self.reader.read(ram, include_world=False)
        presentation = {'draw_pass': None, 'reason': 'original program has no active observed SIM view'}
        if self.collector and self.identity(program) == self.identity(self.program):
            cached = self._paired_video_cache
            if (cached is not None and self.collector.error is None
                    and cached[0] is self.collector
                    and cached[1] == self.collector.paired_video
                    and cached[2] is self.core.last_video
                    and cached[3] is getattr(self.collector, 'presented', None)):
                presentation = cached[4]
            else:
                presentation = self.collector.paired_video(self.core.last_video)
        elif self.frontend:
            candidate=self.frontend.paired_video(self.core.last_video,ram)
            if self.identity(candidate.get('frontend_program'))==self.identity(program):
                presentation=candidate
        if state:
            ds = state['load_segment']*16 + 0x19E00
            offset, segment = struct.unpack_from('<HH',ram,ds+0x6D50)
            address = segment*16+offset
            if ram[address:address+len(self.shape_bytes)] != self.shape_bytes:
                # SIM can be initializing. Only a completed observed draw
                # turns a resource mismatch into a hard attribution error.
                if presentation.get('draw_pass'): raise ValueError('original SHAPE.TBL differs during observed drawing')
                state = None
        result = {'program': program, 'state': state, 'presentation': presentation,
                  'render_epoch': self.epoch}
        if self.loop_diagnostics:
            # The diagnostic can be newer than the displayed buffer. Never use
            # it to replace the VGA-paired state or the original pass geometry.
            current = active_program(self.core.conventional_memory())
            diagnostic = self.collector.loop_diagnostic if (self.collector and program
                and program['name'] == 'SIM'
                and self.identity(program) == self.identity(self.program) == self.identity(current)) else None
            result['loop_diagnostic'] = dict(diagnostic, render_epoch=self.epoch) if diagnostic else None
        return result

    def close(self, *, preserve_frontend=False):
        self.readiness.pending = None
        self.crew.last_message = 0
        self.radio.last_message = 0
        self.audio_state = {"active": False, "enabled": False, "loops": {}}
        self._post_ram = None
        self._post_ram_frame = (-1, -1)
        self._paired_video_cache = None
        if self.collector:
            self.collector.detach(self.core)
            self.collector = None
        if not preserve_frontend:
            self.program = None
            if self.frontend:
                self.frontend.detach(self.core)
                self.frontend = None
