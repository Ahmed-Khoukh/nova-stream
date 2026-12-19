import '../models/parsed_stream_item.dart';

/// FreeLegalChannels provides verified, 100% legal out-of-the-box channels for demo and immediate streaming.
class FreeLegalChannels {
  FreeLegalChannels._();

  static const List<ParsedStreamItem> channels = [
    // --- Live News (Arabic & English) ---
    ParsedStreamItem(
      id: 'free_skynews_ar',
      title: 'Sky News Arabia - سكاي نيوز عربية',
      streamUrl: 'https://stream.skynewsarabia.com/hls/sna.m3u8',
      logoUrl: 'https://upload.wikimedia.org/wikipedia/commons/thumb/e/e0/Sky_News_Arabia_Logo.svg/320px-Sky_News_Arabia_Logo.svg.png',
      categoryName: 'News الأخبار',
      type: StreamType.live,
    ),
    ParsedStreamItem(
      id: 'free_aj_ar',
      title: 'Al Jazeera Arabic - الجزيرة الإخبارية',
      streamUrl: 'https://live-hls-web-aja.getaj.net/AJA/01.m3u8',
      logoUrl: 'https://raw.githubusercontent.com/iptv-org/epg/master/sites/aljazeera.net/aljazeera.net_ar.png',
      categoryName: 'News الأخبار',
      type: StreamType.live,
    ),
    ParsedStreamItem(
      id: 'free_aj_en',
      title: 'Al Jazeera English HD',
      streamUrl: 'https://live-hls-web-aje.getaj.net/AJE/01.m3u8',
      logoUrl: 'https://raw.githubusercontent.com/iptv-org/epg/master/sites/aljazeera.net/aljazeera.net_en.png',
      categoryName: 'News الأخبار',
      type: StreamType.live,
    ),
    ParsedStreamItem(
      id: 'free_dw_ar',
      title: 'DW Arabic - دويتشه فيله',
      streamUrl: 'https://dwamdstream104.akamaized.net/hls/live/2015530/dwstream104/index.m3u8',
      logoUrl: 'https://upload.wikimedia.org/wikipedia/commons/thumb/7/75/Deutsche_Welle_symbol_2012.svg/300px-Deutsche_Welle_symbol_2012.svg.png',
      categoryName: 'News الأخبار',
      type: StreamType.live,
    ),
    ParsedStreamItem(
      id: 'free_f24_ar',
      title: 'France 24 Arabic - فرانس 24',
      streamUrl: 'https://stream.france24.com/hls/ar/main.m3u8',
      logoUrl: 'https://upload.wikimedia.org/wikipedia/commons/thumb/0/07/France_24_logo.svg/300px-France_24_logo.svg.png',
      categoryName: 'News الأخبار',
      type: StreamType.live,
    ),

    // --- Sports & Action ---
    ParsedStreamItem(
      id: 'free_redbull_tv',
      title: 'Red Bull TV Sports & Action HD',
      streamUrl: 'https://rbmn-live.akamaized.net/hls/live/590964/BoRB-AT/master.m3u8',
      logoUrl: 'https://upload.wikimedia.org/wikipedia/en/thumb/f/f5/Red_Bull_TV_logo.svg/320px-Red_Bull_TV_logo.svg.png',
      categoryName: 'Sports الرياضة',
      type: StreamType.live,
    ),
  ];
}
