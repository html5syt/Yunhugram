//! 轻量级 RTMP AMF0 编解码与 FLV 视频帧头解析，供本地 RTMP 推流服务使用。
use std::collections::HashMap;

#[derive(Debug, Clone)]
pub enum AmfValue {
    Number(f64),
    Bool(bool),
    String(String),
    Object(HashMap<String, AmfValue>),
    #[allow(dead_code)]
    Array(Vec<AmfValue>),
    Null,
}

impl AmfValue {
    pub fn as_str(&self) -> Option<&str> {
        match self {
            AmfValue::String(s) => Some(s.as_str()),
            _ => None,
        }
    }
    pub fn as_f64(&self) -> Option<f64> {
        match self {
            AmfValue::Number(n) => Some(*n),
            _ => None,
        }
    }
    pub fn as_obj(&self) -> Option<&HashMap<String, AmfValue>> {
        match self {
            AmfValue::Object(m) => Some(m),
            _ => None,
        }
    }
}

pub fn decode_amf0_all(data: &[u8]) -> Vec<AmfValue> {
    let mut pos = 0;
    let mut out = Vec::new();
    while pos < data.len() {
        match decode_one(data, &mut pos, 0) {
            Some(v) => out.push(v),
            None => break,
        }
    }
    out
}

fn decode_one(data: &[u8], pos: &mut usize, depth: usize) -> Option<AmfValue> {
    if depth > 16 {
        return None;
    }
    let marker = *data.get(*pos)?;
    *pos += 1;
    match marker {
        0x00 => {
            if *pos + 8 > data.len() {
                return None;
            }
            let bytes: [u8; 8] = data[*pos..*pos + 8].try_into().ok()?;
            *pos += 8;
            Some(AmfValue::Number(f64::from_be_bytes(bytes)))
        }
        0x01 => {
            let b = *data.get(*pos)?;
            *pos += 1;
            Some(AmfValue::Bool(b != 0))
        }
        0x02 => Some(AmfValue::String(read_str(data, pos)?)),
        0x03 => Some(AmfValue::Object(read_obj(data, pos, depth + 1)?)),
        0x05 | 0x06 | 0x0d => Some(AmfValue::Null),
        0x07 => {
            if *pos + 2 > data.len() {
                return None;
            }
            *pos += 2;
            Some(AmfValue::Null)
        }
        0x08 => {
            if *pos + 4 > data.len() {
                return None;
            }
            *pos += 4;
            Some(AmfValue::Object(read_obj(data, pos, depth + 1)?))
        }
        0x0a => {
            // Strict Array (OBS 29.1+/30+ Enhanced RTMP fourCcList)
            if *pos + 4 > data.len() {
                return None;
            }
            let count = u32::from_be_bytes([
                data[*pos],
                data[*pos + 1],
                data[*pos + 2],
                data[*pos + 3],
            ]) as usize;
            *pos += 4;
            let safe_count = count.min(1024);
            let mut items = Vec::with_capacity(safe_count);
            for _ in 0..safe_count {
                items.push(decode_one(data, pos, depth + 1)?);
            }
            Some(AmfValue::Array(items))
        }
        0x0b => {
            if *pos + 10 > data.len() {
                return None;
            }
            let bytes: [u8; 8] = data[*pos..*pos + 8].try_into().ok()?;
            *pos += 10;
            Some(AmfValue::Number(f64::from_be_bytes(bytes)))
        }
        0x0c => {
            if *pos + 4 > data.len() {
                return None;
            }
            let len = u32::from_be_bytes([
                data[*pos],
                data[*pos + 1],
                data[*pos + 2],
                data[*pos + 3],
            ]) as usize;
            *pos += 4;
            if *pos + len > data.len() {
                return None;
            }
            let s = String::from_utf8_lossy(&data[*pos..*pos + len]).into_owned();
            *pos += len;
            Some(AmfValue::String(s))
        }
        _ => None,
    }
}

fn read_str(data: &[u8], pos: &mut usize) -> Option<String> {
    if *pos + 2 > data.len() {
        return None;
    }
    let len = u16::from_be_bytes([data[*pos], data[*pos + 1]]) as usize;
    *pos += 2;
    if *pos + len > data.len() {
        return None;
    }
    let s = String::from_utf8_lossy(&data[*pos..*pos + len]).into_owned();
    *pos += len;
    Some(s)
}

fn read_obj(data: &[u8], pos: &mut usize, depth: usize) -> Option<HashMap<String, AmfValue>> {
    let mut map = HashMap::new();
    while *pos + 3 <= data.len() {
        if data[*pos] == 0x00 && data[*pos + 1] == 0x00 && data[*pos + 2] == 0x09 {
            *pos += 3;
            return Some(map);
        }
        let key = read_str(data, pos)?;
        let val = decode_one(data, pos, depth + 1)?;
        map.insert(key, val);
    }
    Some(map)
}

pub fn encode_string(buf: &mut Vec<u8>, s: &str) {
    buf.push(0x02);
    let bytes = s.as_bytes();
    buf.extend_from_slice(&(bytes.len() as u16).to_be_bytes());
    buf.extend_from_slice(bytes);
}

pub fn encode_number(buf: &mut Vec<u8>, n: f64) {
    buf.push(0x00);
    buf.extend_from_slice(&n.to_be_bytes());
}

pub fn encode_null(buf: &mut Vec<u8>) {
    buf.push(0x05);
}

pub fn encode_object(buf: &mut Vec<u8>, fields: &[(&str, AmfValue)]) {
    buf.push(0x03);
    for (k, v) in fields {
        let kb = k.as_bytes();
        buf.extend_from_slice(&(kb.len() as u16).to_be_bytes());
        buf.extend_from_slice(kb);
        match v {
            AmfValue::Number(n) => encode_number(buf, *n),
            AmfValue::Bool(b) => {
                buf.push(0x01);
                buf.push(if *b { 1 } else { 0 });
            }
            AmfValue::String(s) => encode_string(buf, s),
            AmfValue::Null | AmfValue::Object(_) | AmfValue::Array(_) => encode_null(buf),
        }
    }
    buf.extend_from_slice(&[0x00, 0x00, 0x09]);
}

pub struct FlvVideoInfo {
    pub keyframe: bool,
    pub codec_id: u8,
    pub avc_packet_type: u8,
}

pub fn parse_flv_video_header(payload: &[u8]) -> Option<FlvVideoInfo> {
    let first = *payload.first()?;
    if (first & 0x80) != 0 {
        let frame_type = (first >> 4) & 0x07;
        let packet_type = first & 0x0f;
        let codec_id = if payload.len() >= 5 {
            match &payload[1..5] {
                b"hvc1" => 12,
                b"av01" => 13,
                b"vp09" => 14,
                _ => 7,
            }
        } else {
            7
        };
        return Some(FlvVideoInfo {
            keyframe: frame_type == 1,
            codec_id,
            avc_packet_type: if packet_type == 0 { 0 } else { 1 },
        });
    }
    let frame_type = (first >> 4) & 0x0f;
    let codec_id = first & 0x0f;
    let avc_packet_type = if codec_id == 7 && payload.len() >= 2 {
        payload[1]
    } else {
        1
    };
    Some(FlvVideoInfo {
        keyframe: frame_type == 1,
        codec_id,
        avc_packet_type,
    })
}
