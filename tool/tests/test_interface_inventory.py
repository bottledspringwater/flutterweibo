import importlib.util
import json
import unittest
from pathlib import Path
spec=importlib.util.spec_from_file_location('inventory',Path(__file__).parents[1]/'interface_inventory.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class InventoryTest(unittest.TestCase):
    def test_source_methods_and_no_invented_verification(self):
        i=m.Inventory();i.source('client.post("api/comments/create", x); final p="/ajax/profile/info";', 'source.js')
        rows=i.export();self.assertEqual(len(rows),2)
        self.assertEqual(rows[0]['methods'],['POST'])
        self.assertTrue(all(not r['verified_usable'] for r in rows))
    def test_har_redacts_values_and_ignores_other_hosts(self):
        entry={'request':{'url':'https://m.weibo.cn/api/comments/create?st=SECRET', 'method':'POST',
          'headers':[{'name':'Cookie','value':'PRIVATE'}], 'postData':{'mimeType':'application/json','text':json.dumps({'content':'PRIVATE_TEXT','st':'SECRET'})}},
          'response':{'status':200,'content':{'text':'PRIVATE_RESPONSE'}}}
        i=m.Inventory();i.har({'log':{'entries':[entry]}},'capture.har')
        text=json.dumps(i.export());self.assertNotIn('SECRET',text);self.assertNotIn('PRIVATE',text)
        self.assertEqual(i.export()[0]['body_fields'],['content','st'])
        self.assertFalse(i.export()[0]['verified_usable'])
        entry['request']['url']='https://example.com/api/comments/create'
        i.har({'log':{'entries':[entry]}},'capture.har');self.assertEqual(len(i.export()),1)
    def test_dedup_and_path_id_normalization(self):
        i=m.Inventory();i.source('"/api/user/123"; "/api/user/456";', 'source.js')
        self.assertEqual(len(i.export()),1);self.assertEqual(i.export()[0]['path'],'/api/user/:id')
    def test_fetch_rejects_api_urls(self):
        for url in ['https://m.weibo.cn/api/config','https://evil.com/a.js','http://h5.sinaimg.cn/a.js']:
            with self.assertRaises(ValueError):m.fetch_script(url)

    def test_dart_directives_assets_and_trailing_slashes_are_ignored(self):
        i = m.Inventory()
        i.source(
            """
import '../feed/feed_controller.dart';
export '../feed/feed_data.dart';
final incomplete = '/api/statuses/';
final img = '/assets/feed/pic.png';
final ok = getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': postId}));
""",
            'sample.dart',
        )
        rows = i.export()
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['host'], 'm.weibo.cn')
        self.assertEqual(rows[0]['path'], '/statuses/show')
        self.assertEqual(rows[0]['methods'], ['GET'])
        self.assertEqual(rows[0]['query_parameters'], ['id'])
        self.assertFalse(rows[0]['verified_usable'])

    def test_four_hosts_dart_uri_and_probe_linking(self):
        i = m.Inventory()
        i.source(
            """
final a = getSearchHtml(Uri.https('s.weibo.com', '/weibo', {'q': kw, 'page': '1'}));
final b = webIm.get('/webim/query_bilateral_friends.json', const {}, uid);
final c = getJson(Uri.https('weibo.com', '/ajax_proxy/chaohua/page', {'containerid': cid}));
final d = getJson(Uri.https('weibo.com', '/l/!/2/wblive/room/show_pc_live.json', {'live_id': lid}));
""",
            'sample.dart',
        )
        i.probe_log(
            '\n'.join([
                'HEALTH_PROBE {"group":"search","name":"searchHtmlSWeibo","source":"search","path":"/weibo","status":"pass","http":200,"count":1,"ms":120}',
                'HEALTH_PROBE {"group":"messages","name":"webimBilateralFriends","source":"webim","path":"/webim/query_bilateral_friends.json","status":"empty","http":200,"count":0,"ms":200}',
                'HEALTH_PROBE {"group":"detail","name":"emptyRepostsControl","source":"mobile","path":"/api/statuses/repostTimeline","status":"fail","weiboCode":0,"errorKind":"invalidResponse"}',
            ]),
            'probe.jsonl',
            probe_date='2026-12-10',
        )
        rows = {(r['host'], r['path']): r for r in i.export()}
        self.assertTrue(rows[('s.weibo.com', '/weibo')]['verified_usable'])
        self.assertEqual(rows[('s.weibo.com', '/weibo')]['query_parameters'], ['page', 'q'])
        self.assertTrue(rows[('api.weibo.com', '/webim/query_bilateral_friends.json')]['verified_usable'])
        self.assertFalse(rows[('weibo.com', '/ajax_proxy/chaohua/page')]['verified_usable'])
        self.assertFalse(rows[('m.weibo.cn', '/api/statuses/repostTimeline')]['verified_usable'])
        self.assertIn(('weibo.com', '/l/!/2/wblive/room/show_pc_live.json'), rows)

if __name__=='__main__':unittest.main()
