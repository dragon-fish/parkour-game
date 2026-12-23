"""Regression checks for the Kismet export; no game assets required."""
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import kismet


class TeleportTests(unittest.TestCase):
    def graph(self, out_name):
        return {'nodes': {
            'p#1': {'cls': 'SeqAct_Interp', 'matinee': 'P.me1#1', 'length': 4.0,
                    'events_at': [{'name': 'tele', 'time': 2.0}],
                    'outs': [{'name': out_name, 'to': [['p#2', 0]]}]},
            'p#2': {'cls': 'SeqAct_Teleport', 'outs': [],
                    'destinations': [{'actor': 'p.Body', 'position': [10.0, 0.0, 0.0], 'basis': []}]}}}

    def matinees(self, absolute):
        keys = {'position': [{'time': 0.0, 'value': [0.0, 0.0, 0.0]}, {'time': 4.0, 'value': [0.0, 0.0, 8.0]}],
                'absolute': absolute}
        # Turned a quarter round: the actor's own +Z is the world's +X.
        frame = {'position': [10.0, 0.0, 0.0], 'basis': [[0.0, 0.0, -1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]]}
        return [{'name': 'P.me1#1', 'groups': [{'actors': ['P.me1.Body'], 'keys': keys}], 'frames': {'P.me1.Body': frame}}]

    def test_a_destination_is_where_its_sequence_has_put_it_when_the_event_fires(self):
        graph = self.graph('tele')
        kismet.settle_teleports(graph, self.matinees(False))
        self.assertEqual(graph['nodes']['p#2']['destinations'][0]['position'], [14.0, 0.0, 0.0])

    def test_completed_is_the_end_of_the_sequence_and_world_keys_are_places(self):
        graph = self.graph('Completed')
        kismet.settle_teleports(graph, self.matinees(True))
        self.assertEqual(graph['nodes']['p#2']['destinations'][0]['position'], [0.0, 0.0, 8.0])

    def test_an_output_that_is_no_moment_of_the_sequence_leaves_the_place_alone(self):
        graph = self.graph('Aborted')
        kismet.settle_teleports(graph, self.matinees(False))
        self.assertEqual(graph['nodes']['p#2']['destinations'][0]['position'], [10.0, 0.0, 0.0])


class ToggleTrackTests(unittest.TestCase):
    def test_a_key_carries_its_group_and_an_unwritten_action_is_off(self):
        classes = {1: 'InterpData', 2: 'InterpGroup', 3: 'InterpTrackToggle', 4: 'InterpTrackMove'}
        props = {1: {'InterpGroups': [2]}, 2: {'GroupName': 'Explo', 'InterpTracks': [4, 3]},
                 3: {'ToggleTrack': [{'Time': 0.5, 'ToggleAction': 'ETTA_On'}, {'Time': 2.0}], 'bFireEventsWhenBackwards': False}}
        package = SimpleNamespace(exports=[1, 2, 3, 4], class_of=lambda export: classes[export])
        reader = SimpleNamespace(pkg=package)
        with patch.object(kismet, '_props', side_effect=lambda _mr, i: props[i]), \
                patch.object(kismet, '_struct_array', side_effect=lambda _mr, v: v or []), \
                patch.object(kismet, '_int_array', side_effect=lambda _mr, v: v or []):
            toggles = kismet._toggles(reader, {'VariableLinks': [{'LinkedVariables': [1]}]})
        self.assertEqual([(t['group'], t['time'], t['action'], t['backwards']) for t in toggles],
                         [('Explo', 0.5, 'on', False), ('Explo', 2.0, 'off', False)])


class CutsceneTests(unittest.TestCase):
    def graph(self, **interp):
        node = {'cls': 'SeqAct_Interp', '_animated': True, 'outs': [{'name': 'Completed', 'to': [['p#2', 0]]}]}
        node.update(interp)
        return {'actors': {'p.Body': {'cls': 'SkeletalMeshActor'}, 'p.Mark': {'cls': 'TdMarker'}},
                'vars': {'v#1': {'cls': 'SeqVar_Player'}, 'v#2': {'cls': 'SeqVar_Object', 'actor': 'p.Cop'}},
                'nodes': {'p#1': node,
                          'p#2': {'cls': 'SeqAct_Teleport', 'outs': [], 'vars': {'Target': ['v#1']}},
                          'p#3': {'cls': 'SeqAct_TdDisablePlayerInput', 'outs': [{'name': 'Out', 'to': [['p#4', 0]]}]},
                          'p#4': {'cls': 'SeqAct_Interp', '_animated': True, 'outs': []},
                          'p#5': {'cls': 'SeqAct_Interp', '_animated': True, 'outs': [{'name': 'Completed', 'to': [['p#6', 0]]}]},
                          'p#6': {'cls': 'SeqAct_Teleport', 'outs': [], 'vars': {'Target': ['v#2']}}}}

    def test_the_players_cutscenes_are_marked_and_a_bystanders_is_not(self):
        graph = self.graph()
        kismet.mark_cutscenes(graph)
        nodes = graph['nodes']
        self.assertTrue(nodes['p#1'].get('cutscene'), 'it teleports the player from its own output')
        self.assertTrue(nodes['p#4'].get('cutscene'), 'it is entered with the input taken away')
        self.assertFalse(nodes['p#5'].get('cutscene'), 'it moves somebody else')
        self.assertNotIn('_animated', nodes['p#5'], 'the working key does not reach the export')

    def test_the_teleport_into_a_cutscene_is_told_from_the_one_out_of_it(self):
        graph = self.graph()
        graph['nodes']['p#1']['outs'].append({'name': 'tele', 'to': [['p#7', 0]]})
        graph['nodes']['p#2']['destinations'] = [{'actor': 'p.Mark'}]
        graph['nodes']['p#7'] = {'cls': 'SeqAct_Teleport', 'outs': [], 'vars': {'Target': ['v#1']},
                                 'destinations': [{'actor': 'p.Body'}]}
        kismet.mark_cutscenes(graph)
        self.assertTrue(graph['nodes']['p#7'].get('onto_stand_in'))
        self.assertFalse(graph['nodes']['p#2'].get('onto_stand_in'))

    def test_what_the_original_lets_the_player_skip_is_a_cutscene_whatever_it_shows(self):
        graph = self.graph()
        graph['nodes']['p#8'] = {'cls': 'SeqAct_Interp', 'outs': [], 'props': {'bIsSkippable': True}}
        graph['nodes']['p#9'] = {'cls': 'SeqAct_Interp', 'outs': [], 'props': {'bIsSkippable': True, 'bLooping': True}}
        kismet.mark_cutscenes(graph)
        self.assertTrue(graph['nodes']['p#8'].get('cutscene'))
        self.assertFalse(graph['nodes']['p#9'].get('cutscene'), 'a loop played through in a frame never ends')

    def test_a_looping_sequence_is_never_played_through(self):
        graph = self.graph(props={'bLooping': True})
        kismet.mark_cutscenes(graph)
        self.assertFalse(graph['nodes']['p#1'].get('cutscene'))


class CheckpointTriggerTests(unittest.TestCase):
    def point(self, middle, *also):
        def node(cls, to, **more):
            return dict({'cls': cls, 'outs': [{'name': 'Touched', 'to': [[t, 0] for t in to]}]}, **more)
        graph = {'actors': {'p.Trigger': {'trigger': {}}}, 'vars': {}, 'nodes': {
            'touch': node('SeqEvent_Touch', ['middle'], originator='p.Trigger'),
            'middle': node(middle, ['point']), 'point': node('SeqAct_TdCheckpoint', [])}}
        for i, cls in enumerate(also):
            graph['nodes']['also%d' % i] = node(cls, ['point'])
        kismet.mark_checkpoint_triggers(graph)
        return graph['nodes']['point']

    def reached(self, middle):
        return self.point(middle).get('touched_by', [])

    def test_one_a_cutscene_reaches_as_well_is_left_to_the_graph_too(self):
        self.assertTrue(self.point('SeqAct_Delay').get('touched_only'))
        self.assertFalse(self.point('SeqAct_Delay', 'SeqAct_Interp').get('touched_only'))

    def test_a_touch_that_leads_straight_to_a_checkpoint_stands_in_for_its_box(self):
        self.assertEqual(self.reached('SeqAct_Delay'), ['p.Trigger'])

    def test_one_behind_a_condition_does_not(self):
        self.assertEqual(self.reached('SeqAct_Gate'), [])


if __name__ == '__main__':
    unittest.main()
