// Atlas pack id → personal status.live endpoint slug. Manual crosswalk; not nearest GPS.
const opsDirectory = <String, String>{
  'wa8': '49-degrees-north', // 49 Degrees North
  '856e1e1c22': 'alpine', // Palisades Tahoe Alpine Meadows
  '997d7146cf': 'alta', // Alta Ski Area
  '12f3da5672': 'alyeska', // Alyeska Resort
  'bb2f095a61': 'angel-fire', // Angel Fire Resort
  'ddfcd5ac64': 'abasin', // Arapahoe Basin
  'aa66e5def0': 'aspen-highlands', // Aspen Highlands
  '8fb45a7d0b': 'aspen-mountain', // Aspen Mountain
  '423403eea4': 'attitash', // Attitash Mountain Resort
  'a30742376d': 'beavercreek', // Beaver Creek Resort (Arrowhead Mountain)
  'bbff099d2c': 'berkshire-east', // Berkshire East Ski Resort
  'ad75ea2dc7': 'big-sky', // Big Sky Resort
  '39b1733f31': 'big-white', // Big White Ski Resort
  '0dfda054f5': 'bluemountain', // Blue Mountain Ski Resort
  '53e57e5358': 'blue-mountain-pa', // Blue Mountain Resort
  'e6db207006': 'bogusbasin', // Bogus Basin Mountain Recreation Area
  '0477cfa1e0': 'bolton-valley', // Bolton Valley Resort
  '26be2eeed8': 'boreal', // Boreal Mountain Resort
  '4e0a90c34d': 'breck', // Breckenridge Ski Resort
  '97af085ebd': 'brettonwoods', // Bretton Woods Ski Area
  'aed7ba91e0': 'brianhead', // Brian Head Resort
  '1faa0f0b1e': 'bridger-bowl', // Bridger Bowl
  'ee8d8abdc5': 'brighton', // Brighton Resort
  '5755f6bf53': 'bromley-mountain', // Bromley Mountain Ski Resort
  '3fefcb9bf9': 'burke-mountain', // Burke Mountain Resort
  'bc4d32c759': 'buttermilk', // Buttermilk
  '8bd3b18cf0': 'caberfae-peaks', // Caberfae Peaks
  '5c1d35d934': 'calabogie', // Calabogie Peaks
  '73891ef309': 'camelback', // Camelback Mountain Resort
  'ebcc64424b': 'canada-olympic-park', // WinSport (Canada Olympic Park)
  '6bb96ae457': 'cannon', // Cannon Mountain
  'c45c06931a': 'cataloochee', // Cataloochee Ski Area
  '0e8fc59761': 'chinapeak', // China Peak Mountain Resort
  '2ee1a29563': 'copper', // Copper Mountain
  'd81d655b2c': 'cranmore-mountain', // Cranmore Mountain Resort
  '97f2f6852c': 'crested-butte', // Crested Butte Mountain Resort
  'wa1': 'crystal-mountain', // Crystal Mountain
  '0906669047': 'cypress-mountain', // Cypress Mountain
  '4b3740af6e': 'deer-valley', // Deer Valley Resort
  '2fb8a470ec': 'devils-head', // Devil's Head Ski Area
  '1bf070192c': 'diamondpeak', // Diamond Peak
  '2441d8c46a': 'dodge-ridge', // Dodge Ridge Ski Area
  'a7fccd1c64': 'donner-ski-ranch', // Donner Ski Ranch
  '7377103d6a': 'eldora', // Eldora
  'acf710ddbe': 'fernie', // Fernie Alpine Resort
  'b647f52079': 'gore-mountain', // Gore Mountain
  '031e8ca204': 'grand-targhee', // Grand Targhee Resort
  '41cf54f6bf': 'granite-peak', // Granite Peak Ski Area
  '2a239323cb': 'greek-peak', // Greek Peak Mountain Resort
  'e6907cc814': 'grouse', // Grouse Mountain
  'a0d89c1c2c': 'gunstock', // Gunstock Recreation Area
  '0c28337780': 'heavenly', // Heavenly Mountain Resort
  '0e224883d8': 'homewood', // Homewood Ski Area
  'd52a31c2db': 'hoodoo', // Hoodoo Ski Area
  '4dbb404df1': 'hunter', // Hunter Mountain
  'b391d5a4b2': 'jackson-hole', // Jackson Hole Mountain Resort
  '255bfb4a60': 'jay-peak', // Jay Peak Resort
  '5b2c40fa2e': 'jiminypeak', // Jiminy Peak Resort
  '9cc8666da0': 'june-mountain', // June Mountain
  '240736b35a': 'keystone', // Keystone
  'c15d04500e': 'kicking-horse', // Kicking Horse Resort
  'fcb9feea27': 'killington', // Killington Resort
  '175f5cd585': 'kimberley', // Kimberley Alpine Resort
  '48d4fc635a': 'king-pine', // King Pine
  '83cba760e5': 'kirkwood', // Kirkwood Mountain Resort
  '3efc5b2616': 'lake-louise', // Lake Louise Ski Area
  '15eb27e5df': 'loon', // Loon Mountain Resort
  'ffee5f773b': 'loveland', // Loveland Basin Ski Area
  '190802bd64': 'mad-river-glen', // Mad River Glen
  'fbc71e2cc3': 'mammoth-lakes', // Mammoth Mountain
  'f72232fb8a': 'manning-park', // Manning Park Resort
  'wa3': 'mission-ridge', // Mission Ridge
  'f7170c6a71': 'monarch', // Monarch Mountain
  'af8c7b3564': 'tremblant', // Mont Tremblant Resort, Station Mont Tremblant
  'c93d7488fe': 'mtbachelor', // Mt. Bachelor
  '761376ba3a': 'mthood', // Mt. Hood Meadows Ski Resort
  '86736a71bd': 'mtpeter', // Mount Peter
  '807e6b5446': 'mtrose', // Mount Rose Ski Tahoe
  '5550bcf758': 'mt-seymour', // Mt Seymour
  '2a03abb4fe': 'mountsnow', // Mount Snow
  '2c2e57a5ce': 'mount-sunapee', // Mount Sunapee
  '66da57465d': 'mthigh', // Mountain High
  '181bea97c9': 'mtbrighton', // Mt Brighton
  'wa7': 'mt-spokane', // Mt. Spokane
  'e1ca0bbe6a': 'nakiska', // Nakiska
  '50896fb872': 'northstar', // Northstar at Tahoe Resort
  '5db328c09a': 'okemo', // Okemo Mountain
  '474aed5a84': 'owlshead', // Owl's Head
  '127064720a': 'palisades', // Palisades Tahoe Olympic Valley
  'bed0e58d7f': 'parkcity', // Park City Mountain Resort
  'e05c2a5b36': 'pats-peak', // Pats Peak
  'b20d804d1d': 'pico', // Pico Mountain Resort
  '1bd6fb2180': 'pine-knob', // Pine Knob Ski & Snowboard Resort
  'c3d9706434': 'pleasant-mountain', // Pleasant Mountain
  'b02b5be890': 'ragged-mountain', // Ragged Mountain Resort
  'fb5daba382': 'red-lodge-mountain', // Red Lodge Mountain
  '4c4d2c93a4': 'red-mountain', // Red Mountain Resort
  '53c0cf995e': 'revelstoke', // Revelstoke Mountain Resort
  'a66e316182': 'saddleback', // Saddleback Mountain
  '8a2effe47f': 'sasquatch-mountain', // Sasquatch Mountain Resort
  'abd19cf571': 'schweitzer', // Schweitzer Mountain Resort
  '846f405ee1': 'shawnee-mountain', // Shawnee Mountain
  '2f54627dcc': 'sierra', // Sierra-at-Tahoe Ski Resort
  'ce4d6e534a': 'silver-star', // Silver Star Mountain Resort
  '975f9c014f': 'smuggs', // Smugglers' Notch Resort
  'f68305a9ea': 'snow-ridge', // Snow Ridge
  'e3551836da': 'snow-valley', // Snow Valley Mountain Resort
  'e014873157': 'snowbasin', // Snowbasin Resort
  '18c2e6b169': 'snowbird', // Snowbird
  'de93e2b52b': 'snowmass', // Aspen Snowmass
  '4b42abb3b4': 'snowshoe', // Snowshoe Mountain
  'f6f61faf7e': 'solitude', // Solitude Mountain Resort
  '90ca824b0d': 'steamboat', // Steamboat Ski Resort
  'wa2': 'stevens', // Stevens Pass
  'bda44a3268': 'stowe', // Stowe Mountain Resort
  'a59e0f10a4': 'stratton', // Stratton Mountain Resort
  'cf5e40176b': 'sugarbowl', // Sugar Bowl Resort
  'd73151369c': 'sugarbush', // Sugarbush Resort
  '124d25f4ff': 'sugarloaf', // Sugarloaf
  'wa6': 'summit-at-snoqualmie', // Summit at Snoqualmie
  '1466ef7b97': 'sun-peaks', // Sun Peaks Resort
  'f810f6f7ce':
      'sunvalley', // Sun Valley - Bald Mountain, same resort-wide report
  'fc013b1cbd': 'sunvalley', // Sun Valley - Dollar Mountain
  'bfe5223d54': 'sunday-river', // Sunday River
  'ef08864205': 'sunshine-village', // Banff Sunshine Village
  '01a571ab66': 'swain', // Swain Ski & Snowboard Resort
  '58ef7cfb78': 'tahoe-donner', // Tahoe Donner Downhill Ski Area
  '50e2149d0e': 'taos', // Taos Ski Valley
  '12496c2e57': 'telluride', // Telluride Ski Area
  '9ba5916b27': 'timberline-lodge', // Timberline Lodge Ski Area
  'b8193e7a46': 'vail', // Vail
  '8477eb026a': 'waterville', // Waterville Valley Resort
  '8671d8fb57': 'west-mountain', // West Mountain Ski Resort
  '79f39d52cb': 'whistler-blackcomb', // Whistler Blackcomb
  'c6ec55f881': 'whiteface', // Whiteface Mountain Ski Center
  '7997c975da': 'whitefish', // Whitefish Mountain Resort
  'babf408c5d': 'wildcat', // Wildcat Mountain
  '80fa6592bd': 'windham', // Windham Mountain Club
  'a4d9730423': 'winter-park', // Winter Park Resort
  '6a2a847a42': 'winterplace', // Winterplace Ski Resort
};

// Operator adapters by reviewed map ID. Report URLs in assets/baker/access.json.
// The Vail Resorts sites refuse requests from this app, so those maps use
// opsDirectory or countsDirectory instead of an operator adapter.
const reportFormats = {
  '00ff1cc1d7': 'table', // Castle Mountain Resort
  '037db02994': 'table', // Sundance Resort
  '0463b3e3a3': 'table', // Wild Mountain
  '059d9c7ac3': 'table', // Whitecap Mountain
  '0aebcec9ed': 'table', // Discovery Ski Area
  '10ca437df3': 'mcp', // Purgatory Resort
  '1717a07a15': 'table', // Mount Evergreen
  '1fc2a367ba': 'table', // Ski Lakeridge
  '20c00e36ef': 'table', // Mount Dufour
  '2f54627dcc': 'sierra', // Sierra-at-Tahoe Ski Resort
  '351c88cd38': 'table', // Plattekill Mountain Ski Area
  '37f80e73eb': 'drupal', // Nordic Mountain
  '41444a60f8': 'table', // Mont Ste. Marie
  '41cf54f6bf': 'alpine', // Granite Peak Ski Area
  '4999afa142': 'table', // Eagle Point
  '4d4769cb3e': 'pgri', // Mount Washington Alpine Resort
  '5c3548e2ad': 'pgri', // Powderhorn
  '5e0105de87': 'mcp', // Pajarito Mountain
  '6183e36244': 'table', // Montana Snowbowl
  '622de55398': 'table', // Big Powderhorn Mountain Resort
  '6378c12379': 'table', // Wintergreen Ski Resort
  '64a7d5ce66': 'table', // Bristol Mountain Ski Resort
  '65082b1f78': 'table', // Eaglecrest Ski Area
  '702a299a9a': 'table', // Mount Ashland
  '77b71a8a3a': 'mcp', // Willamette Pass
  '77df69fc5c': 'table', // The Homestead
  '7c7a06f265': 'table', // Big Rock Mountain
  '7ea75769db': 'table', // Montage Mountain Ski Area
  '83ccddc30b': 'mcp', // Sipapu Ski and Summer Resort
  '8db6da9b37': 'drupal', // Little Switzerland
  '917aa8f9eb': 'alpine', // Lutsen Mountains
  '9a41cd811a': 'mcp', // Lee Canyon
  '9ae41c2170': 'table', // Dagmar
  '9d79ad79c9': 'table', // Snow Trails
  '9e60cf8c96': 'table', // Panorama Mountain Resort
  'ad0ae40b14': 'table', // Lookout Pass
  'ae9d2d37e5': 'table', // Sundown Mountain Resort
  'aed7ba91e0': 'mcp', // Brian Head Resort
  'b20d804d1d': 'card', // Pico Mountain Resort
  'b7330fa175': 'table', // Marble Mountain
  'cfbb2a2f8c': 'table', // Ski Butternut
  'd25a00b15c': 'table', // Holiday Mountain
  'd41da2685c': 'table', // Ski Apache
  'dc44e35ebd': 'table', // Ski Garceau
  'dd371cac2c': 'table', // Snowy Range
  'edc2019b92': 'drupal', // Crystal Ridge (Rock Snowpark)
  'ef89bd2a7c': 'table', // Wisp Resort
  'f3e197d667': 'table', // Antoine Mountain
  'fcb9feea27': 'card', // Killington Resort
  'ff1692ce19': 'alpine', // Jackson Creek Summit
};
const countsDirectory = {
  '45026a056a': 'afton-alps', // Afton Alps
  '50f186a08c': 'seven-springs-mountain-resort', // Seven Springs Mountain Resort
  '72ae685ebc': 'mad-river-mountain', // Mad River Mountain
  '7659cae119': 'liberty-mountain', // Liberty Mountain Resort
  '9634dade81': 'laurel-mountain', // Laurel Mountain Ski Resort
  'c469a8565e': 'jack-frost', // Jack Frost Mountain Resort
  'd261d71f8b': 'whitetail-resort', // Whitetail Resort
  'e08e8b9547': 'hidden-valley-pa', // Hidden Valley Resort
  'e145dc38fb': 'wilmot-mountain', // Wilmot Mountain
  'e7c81bab7f': 'crotched-mountain', // Crotched Mountain Ski & Ride
  'eb30a0aa1e': 'hidden-valley-mo', // Hidden Valley
  'f756eabc11': 'roundtop-mountain-resort', // Roundtop Mountain Resort
  '00a2f63bc3': 'mont-ripley', // Mont Ripley Ski Area
  '019cc9fc15': 'woodward-park-city', // Woodward
  '02043a99ea': 'whispering-pines', // Whispering Pines
  '0258b7f894': 'mount-zion-ski-area', // Mount Zion Ski Area
  '03dd48f1cd': 'granlibakken', // Granlibakken
  '0407a69bf9': 'utah-olympic-park', // Utah Olympic Park
  '06a76ec23e': 'mount-southington', // Mount Southington Ski Area
  '06f9a162c6': 'blacktail-mountain', // Blacktail Mountain Ski Area
  '070bdde968': 'mont-chalco', // Mont Chalco
  '099d68a895': 'crystal-mountain-mi', // Crystal Mountain
  '09dd890fb6': 'chapman-hill-recreation-area', // Chapman Hill Recreation Area
  '09fa9c0b57': 'buffalo-ski-club', // Buffalo Ski Club
  '0afb10ed06': 'beartown-ski-area', // Beartown Ski Area
  '0b17abaa84': 'hunt-hollow-ski-club', // Hunt Hollow Ski Club
  '0d580ff3c9': 'ski-morin-heights', // Ski Morin Heights
  '1019752271': 'spirit-mountain', // Spirit Mountain
  '1225baf876': 'snow-valley-edmonton', // Snow Valley Ski Club
  '13a6a8222a': 'snowhaven', // Snowhaven
  '146163fb18': 'christie-mountain', // Christie Mountain Ski Area
  '14818f63f7': 'chestnut-mountain-resort', // Chestnut Mountain Resort
  '14f757444d': 'granby-ranch', // Granby Ranch
  '1528810416': 'petit-chamonix', // Petit Chamonix
  '1541924832': 'bald-mountain-ski-area', // Bald Mountain Ski Area
  '17ea588889': 'ski-santa-fe', // Ski Santa Fe, Santa Fe, Q38555
  '1829901720': 'mount-pakenham', // Mount Pakenham Ski Hill
  '184f5fb22b': 'mont-rigaud', // Mont Rigaud
  '18c8b77755': 'holimont', // Holimont
  '19355cc996': 'fairview-ski-hill', // Fairview Ski Hill
  '19dd6a00eb': 'warner-canyon', // Warner Canyon Ski Area
  '1af72781d1': 'hogadon-basin', // Hogadon Basin Ski Area
  '1b1888a787': 'nashoba-valley', // Nashoba Valley Ski Area
  '1b5bf336f1': 'brantling-ski-slopes', // Brantling Ski Slopes
  '1c7c8e9fe3': 'hart-highlands-ski-hill', // Hart Highlands Ski Hill
  '1d305a8539': 'wasatch-peaks-ranch', // Wasatch Peaks Ranch
  '1deeacac6f': 'blue-hills', // Blue Hills Ski Area
  '1f678f8bcf': 'boyce-park-ski-area', // Boyce Park Ski Area
  '20ce4e3ef4': 'canaan-valley-resort', // Canaan Valley Resort
  '2261011483': 'earl-bales-ski-area', // Earl Bales Park Ski and Snowboard Centre
  '227e258d06': 'beaver-mountain', // Beaver Mountain
  '245c4ec801': 'pass-powderkeg', // Pass Powderkeg ski
  '2460b29eaf': 'misery-mountain', // Misery Mountain Ski Hill
  '2468eef2c2': 'mont-sainte-anne', // Mont-Sainte-Anne
  '249c13ce1b': 'paoli-peaks', // Paoli Peaks
  '24e7c49bb7': 'snow-summit', // Snow Summit
  '25da60b79e': 'mount-norquay', // Mt Norquay
  '26a5aaa243': 'boler-mountain', // Boler Mountain (London Ski Club)
  '28eec460b8': 'massanutten-resort', // Massanutten Resort
  '2a78e699f6': 'swiss-valley-ski-lodge', // Swiss Valley Ski Lodge
  '2bb544c884': 'mt-holiday', // Mt. Holiday
  '2cc9655195': 'titus-mountain', // Titus Mountain
  '2d3de6ba9f': 'blackhawk-ski-club', // Blackhawk Ski Club
  '2d9679be00': 'the-heights-ski-country-club', // The Heights Ski & Country Club
  '2e17df740d': 'mont-sutton', // Mont Sutton
  '2f8fae919e': 'mont-apic', // Mont Apic
  '30921236c7': 'adanac-ski-hill', // Adanac
  '30ac49798c': 'long-lake', // Long Lake
  '30d0f3f57b': 'buck-hill', // Buck Hill
  '31edd73f2d': 'song-mountain', // Song Mountain Resort
  '323c297958': 'smokey-mountain-ski-club', // Smokey Mountain Ski Club
  '32826a75b8': 'ski-cloudcroft', // Ski Cloudcroft
  '32e3aa771f': 'cazenovia-ski-club', // Cazenovia Ski Club
  '336bc98ab7': 'sunrise-park-resort', // Sunrise Park Resort
  '3599f5958f': 'station-de-ski-du-mont-bellevue', // Station de ski du Mont-Bellevue
  '37a601e365': 'mont-biencourt', // Mont Biencourt
  '37d46e4a13': 'labrador-mountain', // Labrador Mountain
  '3889ec1a0b': 'hilltop-ski-area', // Hilltop Ski Area
  '3b7e0c92aa': 'holiday-valley', // Holiday Valley
  '3d42cf2595': 'cooper-spur', // Cooper Spur Ski Area
  '3ef8f6fcf1': 'the-duck', // The Duck
  '3f0e4ba13a': 'bousquet-mountain', // Bousquet Mountain
  '3f57f83528': 'meadowlark-ski-area', // Meadowlark Ski Area
  '3fda7d7276': 'mount-pleasant-of-edinboro', // Mount Pleasant of Edinboro
  '3ff104ed20': 'skaneateles-ski-club', // Skaneateles Ski Club
  '402fc2ac50': 'centre-de-ski-mont-bechervaise', // Centre de ski Mont Béchervaise
  '407a687967': 'pine-mountain-resort', // Pine Mountain Ski Hill
  '4172c5f80e': 'tyrol-basin', // Tyrol Basin Ski And Snowboard Area
  '41c3f16430': 'belleayre-mountain', // Belleayre Mountain Ski Center
  '41fb64997c': 'mount-pisgah-ski-center', // Mount Pisgah Ski Center
  '42e9a3a4ae': 'mount-maichen-watson-lake', // Mount Maichen (Watson Lake)
  '4366bfd5a9': 'mansfield-ski-club', // Mansfield Ski Club
  '437fbf1cfa': 'boyne-mountain-resort', // Boyne Mountain
  '43ba259ab4': 'parc-du-mont-comi', // Parc du Mont-Comi
  '445f42fc4c': 'arrowhead-recreation-area', // Arrowhead Recreation Area
  '469c0acb80': 'eagle-rock-ski-resort', // Eagle Rock Ski Resort
  '478915f625': 'ski-sundown', // Ski Sundown
  '4a12736531': 'bear-valley', // Bear Valley
  '4a7c1ebd77': 'powder-king-mountain-resort', // Powder King Mountain Resort
  '4be4446908': 'mount-greylock-ski-club', // Mount Greylock Ski Club
  '4c3739bcd6': 'badger-pass', // Badger Pass Ski Area
  '4c7c7bf32e': 'sault-seal', // Sault Seal
  '4d76e22cb8': 'ski-bradford', // Ski Bradford
  '4e235853d2': 'sommet-saint-sauveur', // Sommet Saint-Sauveur
  '4f926b57a5': 'ober-gatlinburg', // Ober Mountain
  '4ffb215e70': 'brimacombe', // Brimacombe
  '507fbb66e6': 'lost-trail-powder-mountain', // Lost Trail
  '5299b83db0': 'hatley-pointe', // Hatley Pointe
  '5342c39d5c': 'the-hideout', // The Hideout
  '54236d7258': 'summit-lake-ski-snowboard-area', // Summit Lake Ski & Snowboard Area
  '5463afa753': 'mont-farlagne', // Mont Farlagne
  '54700e2984': 'tobo-ski', // Tobo-Ski
  '57d79fb159': 'peekn-peak', // Peek'n Peak Ski Area
  '57e49b7c7a': 'kendall-mountain', // Kendall Mountain Recreation Area
  '5a21948b10': 'mulligans-hollow', // Mulligan's Hollow
  '5a36642d3b': 'mount-baldy', // Mt. Baldy
  '5a64171718': 'victor-constant-ski-area', // Victor Constant Ski Area
  '5cc38f1e8e': 'cochrans-ski-area', // Cochran's Ski Area
  '5cfa855cb6': 'ski-saint-bruno', // Ski Saint-Bruno
  '5d845e4caa': 'ski-sawmill', // Ski Sawmill Family Resort
  '5ea9cb8767': 'ski-quechee', // Ski Quechee
  '5eea80c624': 'stony-mountain-ski-area', // Stony Mountain Ski Area
  '5fa5ebdbab': 'craigleith-ski-club', // Craigleith Ski Club
  '5fb6a23c52': 'val-bialas-ski-center', // Val Bialas Ski Center
  '600bc68333': 'mt-abram', // Mount Abram
  '6064368bd5': 'wolf-creek-ski-area', // Wolf Creek Ski Area
  '6287dfef79': 'ski-la-reserve', // Ski La Réserve
  '62ceb4d47c': 'hickory-hills', // Hickory Hills
  '63992fcccb': 'maverick-mountain', // Maverick Mountain Ski Area
  '63dc3ca545': 'mount-joy-ski-and-snow-resort', // Mount Joy Ski and Snow Resort
  '6430ac24f5': 'forest-springs', // Forest Springs
  '65f87092fe': 'mount-fairweather', // Mount Fairweather
  '6623ef0288': 'magic-mountain-idaho', // Magic Mountain Resort
  '66549e9502': 'whaleback-mountain', // Whaleback Mountain
  '684c1e933e': 'elk-mountain', // Elk Mountain Ski Resort
  '6936002fca': 'alpine-valley-resort', // Alpine Valley Resort
  '69ecc34a7e': 'cannonsburg-ski-area', // Cannonsburg Ski Area
  '6a3b47c1f2': 'sunlight-mountain-resort', // Sunlight Mountain Resort
  '6b23d81e61': 'valley-ski-hill', // Valley Ski Hill
  '6bbfad9c34': 'mystic-mountain-ski-area', // Mystic Mountain Ski Area
  '6c75cedf53': 'snowland-resort', // Snowland Resort
  '6cc2ce25c0': 'mount-lemmon-ski-valley', // Mount Lemmon Ski Valley
  '6d498a364e': 'sitzmark-ski-hill', // Sitzmark Ski Hill
  '6d9250737b': 'dryden-ski-club', // Dryden Ski Club
  '6e3cf37a86': 'paul-bunyan', // Paul Bunyan
  '6fbb02c507': 'mohawk-mountain', // Mohawk Mountain Ski Area
  '6ffe1ae27a': 'mont-villa-saguenay', // Mont Villa Saguenay
  '70861c5963': 'welch-village', // Welch Village
  '717ccb3e74': 'holiday-mountain', // Holiday Mountain
  '719481d4fd': 'edelweiss-valley', // Sommet Edelweiss
  '71e46d7776': 'murray-ridge', // Murray Ridge
  '71fb7bc359': 'glen-eden', // Glen Eden
  '722cfabb03': 'hyland-ski-area', // Hyland Hills Ski Area
  '72e6a5cead': 'the-hermitage-club-at-haystack-mountain', // The Hermitage Club at Haystack Mountain
  '7384207766': 'crystella-ski-hill', // Crystella Ski Hill
  '73d6266792': 'kamiskotia', // Kamiskotia
  '74a9ee075b': 'chicopee-ski-summer-resort', // Chicopee
  '75c11dc1a4': 'thrill-hills', // Thrill Hills
  '7621f09991': 'howelsen-hill', // Howelson Hill Ski Area
  '765c86eebc': 'cedar-pass', // Cedar Pass
  '7705c44728': 'mount-jefferson-ski-area', // Mount Jefferson Ski Area
  '77938d5545': 'mt-mcsauba', // Mt. McSauba
  '79034d8003': 'pebble-creek-ski-area', // Pebble Creek
  '795e7390d3': 'norway-mountain-ski-resort', // Norway Mountain Ski Resort
  '7c6b6c90b8': 'le-massif-de-charlevoix', // Le Massif
  '7c75d3d64e': 'hermon-mountain', // Hermon Mountain
  '7c903aa4d3': 'coppervale', // Coppervale
  '7cf1eabadb': 'mccauley-mountain', // McCauley Mountain Ski Area
  '7d59c0541d': 'willard-mountain', // Willard Mountain
  '7fde5f1f30': 'bromont-mountain-resort', // Bromont Montagne d'Expérience
  '8137d9ad8b': 'terry-peak', // Terry Peak Ski Area
  '81c4997cac': 'spruce-mountain-ski-slope', // Spruce Mountain Ski Slope
  '82503d03c8': 'alpine-valley-mi', // Alpine Valley Ski Area
  '82d4a9c6af': 'mont-castor', // Mont Castor
  '8422606db4': 'mount-eyak', // Mount Eyak Ski Area
  '84596f6f62': 'missaukee-mountain', // Missaukee Mountain
  '85110123f8': 'snowflex', // Snowflex
  '85fc451fa6': 'snow-king-mountain', // Snow King Mountain
  '862971b645': 'appalachian-ski-mountain', // Appalachian Mountain Ski Area
  '86e2d7111f': 'camp-fortune', // Camp Fortune
  '888903c7f8': 'mount-cain', // Mount Cain Alpine Park
  '89a8e836ee': 'silverton-mountain', // Silverton Mountain
  '8a9e3e2b96': 'sleeping-giant-winter-sports-area', // Sleeping Giant Winter Sports Area
  '8ab590ce3d': 'tamarack-resort', // Tamarack Resort
  '8ae69019a4': 'teton-pass-ski-resort', // Teton Pass Ski Resort
  '8c22bae2a6': 'lonesome-pine-trails', // Lonesome Pine Trails
  '8d7d150d7e': 'lyndon-outing-club', // Lyndon Outing Club
  '8f8cd7e84f': 'mont-video-quebec', // Mont Vidéo
  '8fa3a61435': 'cloudmont-ski-resort', // Cloudmont Ski Hill
  '8fc255cccf': 'veterans-memorial-ski-area', // Veterans Memorial Ski Area
  '905de8e478': 'mount-itasca', // Mount Itasca
  '92c87ed638': 'mt-hood-skibowl', // Mt. Hood Skibowl
  '93b7345a66': 'tabor-mountain', // Tabor Mountain
  '9453ef0ba7': 'white-pine-resort', // White Pine Resort
  '949e14e86a': 'edmonton-ski-club', // Edmonton Ski Club
  '9540ce2eaa': 'campgaw-mountain', // Campgaw Mountain Ski Area
  '9579e1fd6b': 'pin-rouge', // Pin Rouge
  '957f6debef': 'osler-bluff-ski-club', // Osler Bluff Ski Club
  '9582f5b6b2': 'fox-hill-ski-area', // Fox Hill Ski Area
  '96360545a8': 'blue-knob', // Blue Knob
  '97f333a111': 'cherry-peak', // Cherry Peak Ski Area
  '985fded794': 'steeplechase-ski-snowboard', // Steeplechase Ski & Snowboard
  '986fb5fbbe': 'kissing-bridge', // Kissing Bridge
  '99d043d2f3': 'nubs-nob', // Nub's Nob
  '9a87fe1733': 'mount-holly', // Mt. Holly Ski & Snowboard Resort
  '9b673bef27': 'ascutney-outdoors', // Ascutney Outdoors
  '9b88995e21': 'centre-de-ski-saint-georges', // Centre de ski Saint-Georges
  '9bcc52e573': 'station-touristique-du-massif-du-sud', // Station touristique du Massif du Sud
  '9c1a63f70f': 'ski-land', // Ski Land (Mt Aurora)
  '9c220c04ff': 'mission-ridge-winter-park', // Mission Ridge
  '9cfbb10d90': 'apex-mountain-resort', // Apex Mountain Resort
  '9d345ee9b2': 'kewaunee-county-winter-park', // Kewaunee County Winter Park
  '9e899672db': 'villa-roma-ski-area', // Villa Roma Ski Area
  '9efea5ced8': 'boston-millsbrandywine', // Boston Mills Ski Resort
  '9f2420b8be': 'camden-snow-bowl', // Camden Snow Bowl
  '9f9bcef9f9': 'detroit-mountain', // Detroit Mountain
  '9fc28d1ecb': 'crescent-hill', // Crescent Hill
  'a327cc6b7d': 'tussey-mountain', // Tussey Mountain
  'a344bf36b2': 'gallix', // Gallix
  'a39e1d92fc': 'hockley-valley-resort', // Hockley Valley Resort
  'a4c056d3cf': 'proctor-ski-area', // Proctor Ski area
  'a61619ba49': 'yawgoo-valley', // Yawgoo Valley Ski Area
  'a708a11da2': 'the-mountain-top-at-grand-geneva-resort-spa', // The Mountain Top at Grand Geneva Resort & Spa
  'a757783559': 'beech-mountain-resort', // Beech Mountain Resort
  'a774701c39': 'salmo-ski-area', // Salmo Ski Area
  'a798927924': 'ski-wentworth', // Ski Wentworth
  'a7a65e3a31': 'groupe-plein-air-terrebonne', // Groupe Plein Air Terrebonne
  'a7afe9217e': 'arizona-snowbowl', // Arizona Snowbowl
  'a8f9c9dccc': 'devils-glen-country-club', // Devil's Glen Country Club
  'abc09602f4': 'snow-creek', // Snow Creek
  'ad2ca23399': 'parc-du-mont-saint-mathieu', // Parc du Mont-Saint-Mathieu
  'ad61713aed': 'the-omni-homestead', // The Homestead Ski Area
  'adf32a4104': 'medicine-lodge-ski-area', // Medicine Lodge Ski Area
  'ae19794d24': 'mount-ski-gull', // Mount Ski Gull
  'ae9b4a29a7': 'ski-la-tuque', // Ski La Tuque
  'aeb8752358': 'powder-ridge-mountain-park', // Powder Ridge Ski Area
  'b099bb450d': 'echo-mountain', // Echo Mountain
  'b1364632d6': 'giants-ridge', // Giants Ridge Resort
  'b1d6e56c88': 'kiwissa-ski-hill', // Kiwissa Ski Hill
  'b20765a86c': 'marmot-basin', // Marmot Basin
  'b35f5b6294': 'mont-du-lac', // Mont du Lac
  'b42f99257b': 'pinnacle-ski-club', // Pinnacle Ski Club
  'b5dfef3b51': 'mont-kanasuta', // Mont Kanasuta
  'b63ab69ea4': 'sugar-mountain-resort', // Sugar Mountain Resort
  'b6f6403954': 'big-creek-ski-area', // Big Creek Ski Area
  'b8221428ef': 'timberline-mountain', // Timberline Mountain
  'b8f9ddc866': 'mcintyre-ski-area', // McIntyre Ski Area
  'b91e10d17c': 'treetops-resort', // Treetops Sylvan Resort
  'b97ae1b719': 'big-moose-mountain-ski-area', // Big Moose Mountain Ski Area
  'ba79511563': 'caledon-ski-club', // Caledon Ski Club
  'baea9af7d1': 'sunburst-ski-area', // Sunburst Ski Area
  'bb2ae0b0da': 'middlebury-college-snow-bowl', // Middlebury College Snow Bowl
  'bb3d32861f': 'big-snow-american-dream', // Big Snow American Dream
  'bb52b613d4': 'bruce-mound-winter-sports-area', // Bruce Mound Winter Sports Area
  'bd4bf6f775': 'oglebay-resort', // Oglebay Ski and Snowboard Area
  'bd57f7a10b': 'meany-lodge', // Meany Lodge
  'bdad0f603f': 'vallee-bleue', // Vallée Bleue
  'be94a86de4': 'minnedosa-ski-valley', // Minnedosa Ski Valley
  'befc7bf093': 'rotarun-ski-area', // Rotarun Ski Area
  'bffe916998': 'thunderhill-ski-area', // Thunderhill Ski Area
  'c1b6acfa1d': 'station-du-mont-gleason', // Station du Mont Gleason
  'c1e61233e1': 'red-river-ski-area', // Red River Ski Area
  'c26b6a14ad': 'mont-orford', // Mont Orford
  'c286d4a3e2': 'wachusett-mountain', // Wachusett Mountain Ski Area
  'c2d58fd574': 'sugarloaf-provincial-park', // Sugarloaf Provincial Park
  'c43936ccb7': 'alta-sierra', // Alta Sierra Ski Resort
  'c4757a5ce4': 'mont-olympia', // Sommet Olympia
  'c475bb207c': 'spring-mountain', // Spring Mountain Ski Area
  'c4c20dc482': 'keyes-peak-ski-area', // Keyes Peak Ski Area
  'c4da876949': 'dartmouth-skiway', // Dartmouth Skiway
  'c5b0cf8792': 'abenaki-ski-area', // Abenaki Ski Area
  'c5ff8ef4a8': 'arctic-valley', // Arctic Valley Ski Area
  'c6214e94ed': 'perfect-north-slopes', // Perfect North Slopes
  'c7f41f20d9': 'nordic-valley', // Nordic Valley Resort (Wolf Mountain)
  'c87d8507e9': 'titcomb-mountain', // Titcomb Mountain
  'c91f8af558': 'baldy-mountain-resort', // Mt. Baldy Family Ski Area
  'cb309f9563': 'powers-bluff', // Powers Bluff
  'cca718eb13': 'sandia-peak', // Sandia Peak Ski Area
  'cdb6cb4e86': 'villa-olivia', // Villa Olivia
  'ce18ffa4f5': 'tri-town-ski-and-snowboard-village', // Tri Town Ski and Snowboard Village
  'ce2d1ea9f0': 'mark-arendz-provincial-ski-park-at-brookvale', // Mark Arendz Provincial Ski Park at Brookvale
  'cf12875b27': 'do-mi-ski-ski-area', // Do-Mi-Ski Ski Area
  'cf37a574ef': 'porcupine-mountains-winter-sports-complex', // Porcupine Mountains Winter Sports Complex
  'cf3ab69fbb': 'sapphire-valley', // Sapphire Valley Ski Resort
  'd18777a288': 'cockaigne-ski-resort', // Cockaigne Ski Resort
  'd22f0f8790': 'soda-springs', // Soda Springs
  'd28ead2a3b': 'boyne-highlands', // Boyne Highlands Resort
  'd3baa1478d': 'big-boulder', // Big Boulder Ski Resort Area
  'd403303c86': 'powder-mountain', // Powder Mountain Ski Resort
  'd48c0e91bf': 'mont-gabriel', // Ski Mont Gabriel
  'd55b023b5e': 'deer-mountain', // Deer Mountain Village
  'd5625d5770': 'ski-ward', // Ski Ward
  'd5c50b2101': 'hesperus-ski-area', // Hesperus Ski Area
  'd625471cdf': 'beartooth-basin-summer-ski-area', // Beartooth Basin Summer Ski Area
  'd656c8247f': 'asessippi-ski-area-and-resort', // Asessippi Ski Area and Resort
  'd9628d3f12': 'great-divide', // Great Divide Ski Area
  'd9940cfca8': 'marquette-mountain', // Marquette Mountain
  'da79df30e8': 'cascade-mountain', // Cascade Mountain
  'dbafe8221c': 'kettlebowl', // Kettlebowl
  'dd338ee6d4': 'fairmont-hot-springs-resort', // Fairmont Hot Springs
  'dd39472661': 'centre-de-plein-air-de-levis', // Centre de plein air de Lévis
  'ded1460320': 'station-touristique-baie-des-sables', // Station touristique Baie-des-Sables
  'e0ccc94359': 'soldier-mountain', // Soldier Mountain Ski Area
  'e15b50a324': 'georgian-peaks-club', // Georgian Peaks Club
  'e192443d5e': 'silver-mountain-resort', // Silver Mountain Resort
  'e1d0b629e8': 'alpine-ski-club', // Alpine Ski Club
  'e2935e1292': 'little-ski-hill', // Little Ski Hill
  'e364822f6e': 'yellowstone-club', // Yellowstone Club
  'e3fff6cb64': 'christmas-mountain', // Christmas Mountain
  'e477c62324': 'mont-habitant', // Mont Habitant
  'e53ba6a70e': 'suicide-six', // Saskadena Six
  'e7baae71ee': 'anthony-lakes', // Anthony Lakes Mountain Resort
  'e7c0c8cfc4': 'hillberg-ski-area', // Hillberg Ski Area
  'e8175f28c6': 'shames-mountain', // Shames Mountain
  'e8c8ccd99c': 'bear-mountain', // Bear Mountain
  'e98b740361': 'thunder-ridge', // Thunder Ridge
  'e9c9e60a1e': 'brundage-mountain', // Brundage Mountain
  'e9f4c73d0c': 'campton-mountain', // Campton Mountain
  'eaa57c06c2': 'valle-du-parc', // Vallee du Parc
  'ebd19a892d': 'mt-shasta-ski-park', // Mt. Shasta Ski Park
  'ece37a3cea': 'mont-ti-basse', // Mont Ti-Basse
  'edab1228d9': 'eastlink-park', // Eastlink Park
  'eef059a010': 'birch-hill-ski-and-snowboard-area', // Birch Hill Ski and Snowboard Area
  'ef55fa52ed': 'antelope-butte', // Antelope Butte
  'f00cf1889e': 'black-mountain-nh', // Black Mountain
  'f06942eb4d': 'mt-chinguacousy-ski-and-snowboard-hill', // Mt. Chinguacousy Ski and Snowboard Hill
  'f2a32a6db3': 'camillus', // Camillus
  'f33a7e61c1': 'double-h-ranch-hidden-valley', // Double H Ranch (Hidden Valley)
  'f3e63c296e': 'hickory-ski-center', // Hickory Ski Center
  'f40a9c8755': 'granite-gorge', // Granite Gorge Ski Area
  'f48da80614': 'bryce-resort', // Bryce Resort
  'f50c64e899': 'showdown-montana', // Showdown
  'f56ea774bd': 'mount-kato', // Mount Kato Ski Area
  'f651308868': 'clearwater-ski-hill', // Clearwater Ski Hill
  'f757911baf': 'otis-ridge', // Otis Ridge
  'f9a4eb0837': 'mount-timothy', // Mount Timothy
  'fb4af087a5': 'mont-orignal', // Mont Orignal
  'fbf165c522': 'snobowl-bike-and-ski-area', // Snobowl Bike and Ski area
  'fc0780546f': 'val-saint-cme', // Station touristique Val Saint-Côme
  'fcb3bfddc4': 'mount-bohemia', // Mount Bohemia
  'fce3e4a5f3': 'maple-ski-ridge', // Maple Ski Ridge
  'fd10333d35': 'magic-mountain', // Magic Mountain Ski Area
  'fd7cb54b95': 'val-direne', // Val-d'Irène
  'fda1691956': 'ski-cooper', // Ski Cooper
  'fe207542e3': 'mountain-creek', // Mountain Creek
  'wa10': 'ski-bluewood', // Bluewood
  'wa11': 'hurricane-ridge', // Hurricane Ridge
  'wa12': 'leavenworth-ski-hill', // Leavenworth Ski Hill
  'wa4': 'white-pass', // White Pass
  'wa9': 'loup-loup-ski-bowl', // Loup Loup
};
