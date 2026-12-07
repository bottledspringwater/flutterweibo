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
if __name__=='__main__':unittest.main()
