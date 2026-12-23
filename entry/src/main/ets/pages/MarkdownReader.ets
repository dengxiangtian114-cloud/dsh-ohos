/**
 * MarkdownReader — 轻量、离线的 Markdown 阅读组件，用于设置页展示更新日志。
 * 支持标题、段落、无序/有序列表、引用、代码块、分隔线、表格（等宽展示）、
 * 行内粗体、行内代码、链接与任务列表。
 */

class MdInline {
  text: string = '';
  bold: boolean = false;
  code: boolean = false;
  link: boolean = false;
}

class MdBlock {
  kind: string = 'paragraph'; // heading | paragraph | list | code | quote | hr | table
  level: number = 0;
  text: string = '';
  ordered: boolean = false;
  marker: string = '';
  indent: number = 0;
}

@Component
export struct MarkdownReader {
  @Prop markdown: string = '';
  @State blocks: MdBlock[] = [];

  aboutToAppear(): void {
    this.blocks = this.parseBlocks(this.markdown);
  }

  private newBlock(kind: string): MdBlock {
    const block = new MdBlock();
    block.kind = kind;
    return block;
  }

  private isTableSeparator(line: string): boolean {
    const s = line.trim();
    if (s.indexOf('-') < 0 || s.indexOf('|') < 0) {
      return false;
    }
    for (let i = 0; i < s.length; i++) {
      const ch = s.charAt(i);
      if (ch !== '|' && ch !== '-' && ch !== ':' && ch !== ' ') {
        return false;
      }
    }
    return true;
  }

  private parseList(line: string): MdBlock | null {
    let spaces = 0;
    while (spaces < line.length && line.charAt(spaces) === ' ') {
      spaces++;
    }
    const rest = line.substring(spaces);
    if (rest.length < 2) {
      return null;
    }
    let ordered = false;
    let marker = '';
    let text = '';
    const first = rest.charAt(0);
    if ((first === '-' || first === '*' || first === '+') && rest.charAt(1) === ' ') {
      marker = '-';
      text = rest.substring(2);
    } else if (first >= '0' && first <= '9') {
      let p = 0;
      while (p < rest.length && rest.charAt(p) >= '0' && rest.charAt(p) <= '9') {
        p++;
      }
      if (p > 0 && p + 1 < rest.length && (rest.charAt(p) === '.' || rest.charAt(p) === ')') &&
        rest.charAt(p + 1) === ' ') {
        ordered = true;
        marker = rest.substring(0, p + 1);
        text = rest.substring(p + 2);
      } else {
        return null;
      }
    } else {
      return null;
    }
    text = text.trim();
    if (text.startsWith('[ ] ')) {
      text = '☐ ' + text.substring(4);
    } else if (text.toLowerCase().startsWith('[x] ')) {
      text = '☑ ' + text.substring(4);
    }
    const block = new MdBlock();
    block.kind = 'list';
    block.ordered = ordered;
    block.marker = ordered ? marker : '•';
    block.indent = Math.floor(spaces / 2);
    block.text = text;
    return block;
  }

  private parseBlocks(source: string): MdBlock[] {
    const out: MdBlock[] = [];
    const lines: string[] = source.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
    let para: string[] = [];
    let i = 0;
    const flushPara = () => {
      if (para.length > 0) {
        const block = new MdBlock();
        block.kind = 'paragraph';
        block.text = para.join(' ');
        out.push(block);
        para = [];
      }
    };
    while (i < lines.length) {
      const line = lines[i];
      const trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        flushPara();
        const codeLines: string[] = [];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.push(lines[i]);
          i++;
        }
        if (i < lines.length) {
          i++;
        }
        const block = new MdBlock();
        block.kind = 'code';
        block.text = codeLines.join('\n');
        out.push(block);
        continue;
      }
      if (trimmed.length === 0) {
        flushPara();
        i++;
        continue;
      }
      // 标题
      let hashes = 0;
      while (hashes < line.length && line.charAt(hashes) === '#') {
        hashes++;
      }
      if (hashes >= 1 && hashes <= 6 && hashes < line.length && line.charAt(hashes) === ' ') {
        flushPara();
        const block = new MdBlock();
        block.kind = 'heading';
        block.level = hashes;
        block.text = line.substring(hashes + 1).trim();
        out.push(block);
        i++;
        continue;
      }
      // 分隔线
      if ((trimmed === '---' || trimmed === '***' || trimmed === '___')) {
        flushPara();
        out.push(this.newBlock('hr'));
        i++;
        continue;
      }
      // 表格：当前行和下一行构成表头 + 分隔行时，将连续表格行按等宽文本块展示
      if (line.indexOf('|') >= 0 && i + 1 < lines.length && this.isTableSeparator(lines[i + 1])) {
        flushPara();
        const tableLines: string[] = [];
        const tableStart = i;
        while (i < lines.length && lines[i].indexOf('|') >= 0 && lines[i].trim().length > 0) {
          if (!(i === tableStart + 1 && this.isTableSeparator(lines[i]))) {
            tableLines.push(lines[i]);
          }
          i++;
        }
        const block = new MdBlock();
        block.kind = 'table';
        block.text = tableLines.join('\n');
        out.push(block);
        continue;
      }
      // 引用：合并连续引用行
      if (trimmed.startsWith('>')) {
        flushPara();
        const quoteLines: string[] = [];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          let q = lines[i].trim().substring(1);
          if (q.startsWith(' ')) {
            q = q.substring(1);
          }
          quoteLines.push(q);
          i++;
        }
        const block = new MdBlock();
        block.kind = 'quote';
        block.text = quoteLines.join('\n');
        out.push(block);
        continue;
      }
      // 列表
      const listBlock = this.parseList(line);
      if (listBlock !== null) {
        flushPara();
        out.push(listBlock);
        i++;
        continue;
      }
      // 普通段落
      para.push(trimmed);
      i++;
    }
    flushPara();
    return out;
  }

  private parseInline(text: string): MdInline[] {
    const out: MdInline[] = [];
    let buf = '';
    let i = 0;
    const pushBuf = () => {
      if (buf.length > 0) {
        const seg = new MdInline();
        seg.text = buf;
        out.push(seg);
        buf = '';
      }
    };
    while (i < text.length) {
      const ch = text.charAt(i);
      if (ch === '\\' && i + 1 < text.length) {
        buf += text.charAt(i + 1);
        i += 2;
        continue;
      }
      if ((ch === '*' || ch === '_') && i + 1 < text.length && text.charAt(i + 1) === ch) {
        const close = text.indexOf(ch + '' + ch, i + 2);
        if (close > i + 2) {
          pushBuf();
          const seg = new MdInline();
          seg.text = text.substring(i + 2, close);
          seg.bold = true;
          out.push(seg);
          i = close + 2;
          continue;
        }
      }
      if (ch === '`') {
        const close = text.indexOf('`', i + 1);
        if (close > i + 1) {
          pushBuf();
          const seg = new MdInline();
          seg.text = text.substring(i + 1, close);
          seg.code = true;
          out.push(seg);
          i = close + 1;
          continue;
        }
      }
      if (ch === '[' || (ch === '!' && i + 1 < text.length && text.charAt(i + 1) === '[')) {
        const image = ch === '!';
        const labelStart = image ? i + 2 : i + 1;
        const labelEnd = text.indexOf(']', labelStart);
        if (labelEnd > 0 && labelEnd + 1 < text.length && text.charAt(labelEnd + 1) === '(') {
          const urlEnd = text.indexOf(')', labelEnd + 2);
          if (urlEnd > labelEnd + 2) {
            pushBuf();
            const label = text.substring(labelStart, labelEnd);
            const url = text.substring(labelEnd + 2, urlEnd);
            const seg = new MdInline();
            seg.text = (image ? '🖼 ' : '') + label;
            seg.link = true;
            out.push(seg);
            if (url.length > 0) {
              const u = new MdInline();
              u.text = ' (' + url + ')';
              u.link = true;
              out.push(u);
            }
            i = urlEnd + 1;
            continue;
          }
        }
      }
      buf += ch;
      i++;
    }
    pushBuf();
    return out;
  }

  private headingSize(level: number): number {
    if (level === 1) {
      return 24;
    }
    if (level === 2) {
      return 21;
    }
    if (level === 3) {
      return 18;
    }
    return 16;
  }

  @Builder
  inline(text: string, size: number, color: string, boldAll: boolean) {
    Text() {
      ForEach(this.parseInline(text), (seg: MdInline) => {
        Span(seg.text)
          .fontSize(size)
          .fontColor(seg.code ? '#B42318' : (seg.link ? '#0A59F7' : color))
          .fontWeight(boldAll || seg.bold ? FontWeight.Bold : FontWeight.Normal)
          .fontFamily(seg.code ? 'monospace' : '')
          .decoration({
            type: seg.link ? TextDecorationType.Underline : TextDecorationType.None,
            color: seg.link ? '#0A59F7' : color
          })
      }, (seg: MdInline, index: number) => `${index}-${seg.text}`)
    }
    .lineHeight(0)
    .copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  blockView(block: MdBlock) {
    if (block.kind === 'heading') {
      this.inline(block.text, this.headingSize(block.level), '#1C1C1E', true)
    } else if (block.kind === 'paragraph') {
      this.inline(block.text, 14, '#3C3C43', false)
    } else if (block.kind === 'list') {
      Row({ space: 6 }) {
        Text(block.marker)
          .fontSize(14)
          .fontColor('#0A59F7')
          .width(block.ordered ? 26 : 12)
          .textAlign(block.ordered ? TextAlign.End : TextAlign.Center)
        Column() {
          this.inline(block.text, 14, '#3C3C43', false)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: block.indent * 14, top: 1, bottom: 1 })
      .alignItems(VerticalAlign.Top)
    } else if (block.kind === 'code' || block.kind === 'table') {
      Text(block.text)
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor('#2D2D30')
        .lineHeight(18)
        .copyOption(CopyOptions.LocalDevice)
        .width('100%')
        .padding(12)
        .backgroundColor('#F6F8FA')
        .borderRadius(10)
    } else if (block.kind === 'quote') {
      Column() {
        this.inline(block.text.replace(/\n/g, ' '), 13, '#5B5B60', false)
      }
      .width('100%')
      .padding({ left: 10, top: 2, bottom: 2 })
      .alignItems(HorizontalAlign.Start)
      .border({ width: { left: 3 }, color: '#C9CDD4' })
    } else if (block.kind === 'hr') {
      Divider()
        .color('#E5E6EB')
    }
  }

  build() {
    Column({ space: 10 }) {
      ForEach(this.blocks, (block: MdBlock, index: number) => {
        this.blockView(block)
      }, (block: MdBlock, index: number) => `${index}-${block.kind}-${block.text.substring(0, 12)}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
