#include "compiler/Parser.hpp"

#include <algorithm>
#include <fstream>
#include <iterator>
#include <utility>

#include "compiler/Lexer.hpp"
#include "compiler/NumberLiteral.hpp"

namespace Glang {

static bool loadModuleSourceForOperators(const std::string& modPath,
                                         std::string& sourceCode) {
  std::string relativePath = modPath;
  for (char& c : relativePath) {
    if (c == '.') c = '/';
  }
  relativePath += ".g";

  const std::vector<std::string> searchPaths = {
      relativePath,
      "std/" + relativePath,
      "../" + relativePath,
      "../std/" + relativePath,
      "examples/" + relativePath,
      "../examples/" + relativePath,
      "/app/applet/cpp/" + relativePath,
      "/app/applet/cpp/std/" + relativePath,
      "/app/applet/cpp/examples/" + relativePath};

  for (const auto& path : searchPaths) {
    std::ifstream file(path);
    if (file.is_open()) {
      sourceCode = std::string((std::istreambuf_iterator<char>(file)),
                               std::istreambuf_iterator<char>());
      return true;
    }
  }
  return false;
}

Parser::Parser(std::vector<Token> tokens) : m_tokens(std::move(tokens)) {}

const Token& Parser::peek() const {
    return m_tokens[m_current];
}

const Token& Parser::peekNext() const {
    if (m_current + 1 >= m_tokens.size()) return m_tokens.back();
    return m_tokens[m_current + 1];
}

const Token& Parser::previous() const {
    if (m_current == 0) return m_tokens[0];
    return m_tokens[m_current - 1];
}

bool Parser::isAtEnd() const {
    return peek().kind == TokenKind::EndOfFile;
}

Token Parser::advance() {
    if (!isAtEnd()) m_current++;
    return previous();
}

bool Parser::check(TokenKind kind) const {
    if (isAtEnd()) return false;
    return peek().kind == kind;
}

bool Parser::match(TokenKind kind) {
    if (check(kind)) {
        advance();
        return true;
    }
    return false;
}

Token Parser::consume(TokenKind kind, const std::string& message) {
    if (check(kind)) return advance();
    error(peek().loc, message, peek().lexeme);
    return peek();
}

void Parser::error(const Location& loc, const std::string& message, const std::string& token) {
    std::string tokStr = token.empty() ? peek().lexeme : token;
    m_errors.emplace_back(message, loc.line, loc.column, loc.filename, tokStr);
}

void Parser::synchronize() {
    advance();
    while (!isAtEnd()) {
        if (previous().kind == TokenKind::Semicolon) return;
        switch (peek().kind) {
            case TokenKind::KwStruct:
            case TokenKind::KwUnion:
            case TokenKind::KwEnum:
            case TokenKind::KwIf:
            case TokenKind::KwSwitch:
            case TokenKind::KwReturn:
            case TokenKind::KwYield:
            case TokenKind::KwImport:
                return;
            default:
                break;
        }
        advance();
    }
}

TypeASTPtr Parser::parseTemplateArgument() {
    Location loc = peek().loc;
    if (check(TokenKind::IntegerLiteral)) {
        Token tok = advance();
        long long val = 0;
        parseSignedIntegerLiteral(tok.lexeme, false, val);
        auto node = std::make_shared<TypeASTNode>(loc, tok.lexeme);
        node->isConstValue = true;
        node->constIntValue = val;
        node->constValueLiteral = tok.lexeme;
        node->constValueTypeName = "int";
        return node;
    }
    if (check(TokenKind::Minus) && peekNext().kind == TokenKind::IntegerLiteral) {
        advance();
        Token tok = advance();
        long long val = 0;
        parseSignedIntegerLiteral(tok.lexeme, true, val);
        std::string lit = "-" + tok.lexeme;
        auto node = std::make_shared<TypeASTNode>(loc, lit);
        node->isConstValue = true;
        node->constIntValue = val;
        node->constValueLiteral = lit;
        node->constValueTypeName = "int";
        return node;
    }
    if (check(TokenKind::CharLiteral)) {
        Token tok = advance();
        unsigned char ch = tok.lexeme.empty() ? 0 : static_cast<unsigned char>(tok.lexeme[0]);
        std::string lit = "'" + tok.lexeme + "'";
        auto node = std::make_shared<TypeASTNode>(loc, lit);
        node->isConstValue = true;
        node->constIntValue = static_cast<long long>(ch);
        node->constValueLiteral = lit;
        node->constValueTypeName = "char";
        return node;
    }
    if (check(TokenKind::KwTrue) || check(TokenKind::KwFalse)) {
        Token tok = advance();
        bool bval = tok.kind == TokenKind::KwTrue;
        std::string lit = bval ? "true" : "false";
        auto node = std::make_shared<TypeASTNode>(loc, lit);
        node->isConstValue = true;
        node->constIntValue = bval ? 1 : 0;
        node->constValueLiteral = lit;
        node->constValueTypeName = "bool";
        return node;
    }
    return parseType();
}

bool Parser::parseGenericParamItem(
    std::vector<std::string>& typeParams,
    std::map<std::string, TypeASTPtr>& constParamTypes,
    bool allowPack) {
    if (match(TokenKind::KwConst)) {
        if (check(TokenKind::KwConst)) {
            return false;
        }
        TypeASTPtr paramType = parseType();
        if (!paramType || !check(TokenKind::Identifier)) return false;
        std::string paramName = advance().lexeme;
        typeParams.push_back(paramName);
        constParamTypes[paramName] = paramType;
        return true;
    }
    if (check(TokenKind::Identifier)) {
        std::string paramName = advance().lexeme;
        if (match(TokenKind::DotDotDot)) {
            if (allowPack) {
                error(previous().loc, "Generic variadic type packs (<T...>) are not supported");
            }
            return false;
        }
        typeParams.push_back(paramName);
        return true;
    }
    return false;
}

TypeASTPtr Parser::parseType() {
    Location loc = peek().loc;
    bool isConst = match(TokenKind::KwConst);

    TypeASTPtr typeAst = nullptr;

    if (match(TokenKind::LParen)) {
        std::vector<TypeASTPtr> innerTypes;
        while (!isAtEnd() && !check(TokenKind::RParen)) {
            innerTypes.push_back(parseType());
            if (!match(TokenKind::Comma)) break;
        }
        consume(TokenKind::RParen, "Expected ')' in type");

        typeAst = std::make_shared<TypeASTNode>(loc, "tuple");
        typeAst->isTuple = true;
        typeAst->tupleElementTypes = innerTypes;
        if (check(TokenKind::Arrow)) {
            error(peek().loc,
                  "Arrow-style function types are not supported; use a C-style function pointer");
        }
    } else {
        std::string name;
        if (match(TokenKind::KwVoid)) name = "void";
        else if (match(TokenKind::KwBool)) name = "bool";
        else if (match(TokenKind::KwChar)) name = "char";
        else if (match(TokenKind::KwUChar)) name = "uchar";
        else if (match(TokenKind::KwShort)) name = "short";
        else if (match(TokenKind::KwUShort)) name = "ushort";
        else if (match(TokenKind::KwInt)) name = "int";
        else if (match(TokenKind::KwUInt)) name = "uint";
        else if (match(TokenKind::KwLong)) name = "long";
        else if (match(TokenKind::KwULong)) name = "ulong";
        else if (match(TokenKind::KwFloat)) name = "float";
        else if (match(TokenKind::KwDouble)) name = "double";
        else if (match(TokenKind::KwAuto)) name = "auto";
        else if (check(TokenKind::Identifier)) {
            name = advance().lexeme;
            while (match(TokenKind::DoubleColon)) {
                Token member = consume(TokenKind::Identifier, "Expected identifier after '::' in type name");
                name += "::" + member.lexeme;
            }
        } else {
            error(loc, "Expected type name");
            return nullptr;
        }

        typeAst = std::make_shared<TypeASTNode>(loc, name);

        if (check(TokenKind::Less)) {
            // `bool <(...)` declares a user-defined `<` operator: the `<`
            // belongs to the function name, not to the return type. Parse
            // template arguments tentatively and fall back when the angle
            // brackets do not form a valid argument list.
            size_t savedPos = m_current;
            size_t savedErrCount = m_errors.size();
            advance();  // consume '<'
            std::vector<TypeASTPtr> templateArgs;
            bool validTemplateArgs = true;
            while (!isAtEnd() && !check(TokenKind::Greater)) {
                size_t beforeArg = m_errors.size();
                TypeASTPtr arg = parseTemplateArgument();
                if (!arg || m_errors.size() != beforeArg) {
                    validTemplateArgs = false;
                    break;
                }
                templateArgs.push_back(arg);
                if (!match(TokenKind::Comma)) break;
            }
            if (validTemplateArgs && match(TokenKind::Greater)) {
                typeAst->templateArgs = std::move(templateArgs);
                while (match(TokenKind::DoubleColon)) {
                    Token member = consume(TokenKind::Identifier, "Expected identifier after '::' in type name");
                    typeAst->name += "::" + member.lexeme;
                }
            } else {
                m_current = savedPos;
                m_errors.resize(savedErrCount);
            }
        }
    }

    if (!isConst && match(TokenKind::KwConst)) {
        isConst = true;
    }
    typeAst->isConst = isConst;

    while (true) {
        // Operator symbols in declarations must be backtick-quoted, so a `*`
        // before the parameter list is normally a pointer return type. The
        // one exception is a bare `*` operator name: leave it unconsumed so
        // the declaration parser can report the missing backticks.
        const bool bareOperatorStar =
            m_parsingOperatorReturnType &&
            peekNext().kind == TokenKind::LParen;
        if (check(TokenKind::Star) && !bareOperatorStar) {
            advance();
            bool ptrConst = match(TokenKind::KwConst);
            auto ptrAst = std::make_shared<TypeASTNode>(loc, typeAst->name + "*");
            ptrAst->isPointer = true;
            ptrAst->isConst = ptrConst;
            ptrAst->pointerBase = typeAst;
            typeAst = ptrAst;
        } else if (match(TokenKind::LBracket)) {
            if (match(TokenKind::RBracket)) {
                bool sliceConst = match(TokenKind::KwConst);
                auto sliceAst = std::make_shared<TypeASTNode>(loc, typeAst->name + "[]");
                sliceAst->isSlice = true;
                sliceAst->isConst = sliceConst;
                sliceAst->elementType = typeAst;
                typeAst = sliceAst;
            } else if (check(TokenKind::IntegerLiteral)) {
                Token szTok = advance();
                consume(TokenKind::RBracket, "Expected ']' after array size");
                bool arrConst = match(TokenKind::KwConst);
                int sz = std::stoi(szTok.lexeme);
                auto arrAst = std::make_shared<TypeASTNode>(loc, typeAst->name + "[" + std::to_string(sz) + "]");
                arrAst->isArray = true;
                arrAst->isConst = arrConst;
                arrAst->arraySize = sz;
                arrAst->elementType = typeAst;
                typeAst = arrAst;
            } else {
                size_t savedPos = m_current;
                size_t savedErrCount = m_errors.size();
                ExprPtr sizeExpr = parseExpression();
                bool parsedAsExpression =
                    sizeExpr && check(TokenKind::RBracket) &&
                    m_errors.size() == savedErrCount;
                if (parsedAsExpression) {
                    consume(TokenKind::RBracket, "Expected ']' after array size");
                    bool arrConst = match(TokenKind::KwConst);
                    auto sizedAst = std::make_shared<TypeASTNode>(
                        loc, typeAst->name + "[runtime]");
                    sizedAst->isArray = true;
                    sizedAst->isConst = arrConst;
                    sizedAst->isRuntimeSizedArray = true;
                    sizedAst->arraySizeExpr = sizeExpr;
                    sizedAst->elementType = typeAst;
                    if (auto id =
                            std::dynamic_pointer_cast<IdentifierExprAST>(sizeExpr)) {
                        sizedAst->isAmbiguousArrayOrMap = true;
                        sizedAst->keyType =
                            std::make_shared<TypeASTNode>(id->loc, id->name);
                    } else if (auto sc = std::dynamic_pointer_cast<
                                   ScopedIdentifierExprAST>(sizeExpr)) {
                        sizedAst->isAmbiguousArrayOrMap = true;
                        sizedAst->keyType = std::make_shared<TypeASTNode>(
                            sc->loc, sc->scopeName + "::" + sc->memberName);
                    }
                    typeAst = sizedAst;
                } else {
                    m_current = savedPos;
                    m_errors.resize(savedErrCount);
                    TypeASTPtr kType = parseType();
                    consume(TokenKind::RBracket,
                            "Expected ']' after hashmap key type");
                    auto mapAst = std::make_shared<TypeASTNode>(
                        loc, typeAst->name + "[" +
                                 (kType ? kType->name : "?") + "]");
                    mapAst->isMap = true;
                    mapAst->keyType = kType;
                    mapAst->elementType = typeAst;
                    typeAst = mapAst;
                }
            }
        } else {
            break;
        }
    }

    // Check C-style function pointer modifier e.g. int (*fn)(int) or int (*)(int)
    if (check(TokenKind::LParen) && peekNext().kind == TokenKind::Star) {
        Location fnLoc = peek().loc;
        advance(); // consume '('
        advance(); // consume '*'
        std::string dName = "";
        if (check(TokenKind::Identifier)) {
            dName = advance().lexeme;
        }
        consume(TokenKind::RParen, "Expected ')' in function pointer declaration");
        consume(TokenKind::LParen, "Expected '(' for function pointer parameters");
        std::vector<TypeASTPtr> fnParams;
        bool isVariadic = false;
        while (!isAtEnd() && !check(TokenKind::RParen)) {
            if (match(TokenKind::DotDotDot)) {
                isVariadic = true;
                break;
            }
            fnParams.push_back(parseType());
            if (!match(TokenKind::Comma)) break;
            if (check(TokenKind::RParen)) {
                error(peek().loc, "Expected parameter type after ','");
                break;
            }
        }

        consume(TokenKind::RParen, "Expected ')' after function pointer parameters");

        auto fnPtrAst = std::make_shared<TypeASTNode>(fnLoc, "func_ptr");
        fnPtrAst->isFunctionType = true;
        fnPtrAst->isFunctionPointer = true;
        fnPtrAst->isVariadic = isVariadic;
        fnPtrAst->returnType = typeAst;
        fnPtrAst->paramTypes = fnParams;
        fnPtrAst->declName = dName;
        typeAst = fnPtrAst;
    }

    return typeAst;
}

ImportStmtAST Parser::parseImport() {
  Location loc = previous().loc;
  std::vector<ImportItem> items;

  while (true) {
    Token modFirst =
        consume(TokenKind::Identifier, "Expected module name after 'import'");
    std::string modPath = modFirst.lexeme;
    while (match(TokenKind::Dot)) {
      Token modNext = consume(TokenKind::Identifier,
                              "Expected identifier after '.' in module name");
      modPath += "." + modNext.lexeme;
    }

    std::vector<std::string> selective;
    if (match(TokenKind::Colon)) {
      while (true) {
        Token sym = consume(TokenKind::Identifier,
                            "Expected symbol name in selective import");
        selective.push_back(sym.lexeme);
        if (!match(TokenKind::Comma)) break;
      }
    }

    items.push_back({modPath, selective});

    if (match(TokenKind::Comma)) {
      continue;
    }
    break;
  }

    match(TokenKind::Semicolon); // consume optional semicolon
    return ImportStmtAST(loc, items);
}

std::vector<Attribute> Parser::parseAttributes() {
    std::vector<Attribute> attributes;
    while (check(TokenKind::LBracket)) {
        advance(); // consume '['
        const bool doubleBracket = match(TokenKind::LBracket);
        while (!isAtEnd() && !check(TokenKind::RBracket)) {
            Location loc = peek().loc;
            Token nameTok = consume(TokenKind::Identifier, "Expected attribute name");
            Attribute attr(loc, nameTok.lexeme);
            if (match(TokenKind::LParen)) {
                while (!isAtEnd() && !check(TokenKind::RParen)) {
                    AttributeArg arg;
                    if (check(TokenKind::Identifier) &&
                        (peekNext().kind == TokenKind::Assign ||
                         peekNext().kind == TokenKind::Colon)) {
                        Token keyTok = advance();
                        advance();  // consume '=' or ':'
                        arg.name = keyTok.lexeme;
                        arg.value = parseExpression();
                    } else {
                        arg.value = parseExpression();
                    }
                    attr.args.push_back(arg);
                    if (!match(TokenKind::Comma)) break;
                }
                consume(TokenKind::RParen, "Expected ')' after attribute arguments");
            }
            attributes.push_back(attr);
            if (!match(TokenKind::Comma)) break;
        }
        consume(TokenKind::RBracket, "Expected ']' after attribute list");
        if (doubleBracket) {
            consume(TokenKind::RBracket, "Expected second ']' after attribute list");
        }
    }
    return attributes;
}

bool Parser::isAttributeNext() {
  if (!check(TokenKind::LBracket)) return false;
  size_t savedPos = m_current;
  size_t savedErrCount = m_errors.size();
  advance();
  const bool doubleBracket = match(TokenKind::LBracket);
  bool isAttr = check(TokenKind::Identifier);
  int depth = doubleBracket ? 2 : 1;
  size_t look = m_current;
  while (isAttr && look < m_tokens.size() && depth > 0) {
    if (m_tokens[look].kind == TokenKind::LBracket) {
      depth++;
    } else if (m_tokens[look].kind == TokenKind::RBracket) {
      depth--;
    }
    look++;
  }
  if (depth != 0 || look >= m_tokens.size()) {
    isAttr = false;
  } else {
    TokenKind nextKind = m_tokens[look].kind;
    isAttr =
        nextKind == TokenKind::KwStruct || nextKind == TokenKind::KwUnion ||
        nextKind == TokenKind::KwEnum || nextKind == TokenKind::KwVoid ||
        nextKind == TokenKind::KwBool || nextKind == TokenKind::KwChar ||
        nextKind == TokenKind::KwUChar || nextKind == TokenKind::KwShort ||
        nextKind == TokenKind::KwUShort || nextKind == TokenKind::KwInt ||
        nextKind == TokenKind::KwUInt || nextKind == TokenKind::KwLong ||
        nextKind == TokenKind::KwULong || nextKind == TokenKind::KwFloat ||
        nextKind == TokenKind::KwDouble || nextKind == TokenKind::KwConst ||
        nextKind == TokenKind::KwAuto || nextKind == TokenKind::KwType ||
        nextKind == TokenKind::LParen ||
        nextKind == TokenKind::Identifier;
  }
  m_current = savedPos;
  m_errors.resize(savedErrCount);
  return isAttr;
}

static bool hasAttributeNamed(const std::vector<Attribute>& attributes,
                              const std::string& name) {
  for (const auto& attribute : attributes) {
    if (attribute.name == name) return true;
  }
  return false;
}

static bool isOperatorNameToken(TokenKind kind) {
  switch (kind) {
    case TokenKind::CustomOperator:
    case TokenKind::Plus:
    case TokenKind::Minus:
    case TokenKind::Star:
    case TokenKind::Slash:
    case TokenKind::Percent:
    case TokenKind::PlusPlus:
    case TokenKind::MinusMinus:
    case TokenKind::Assign:
    case TokenKind::PlusAssign:
    case TokenKind::MinusAssign:
    case TokenKind::StarAssign:
    case TokenKind::SlashAssign:
    case TokenKind::PercentAssign:
    case TokenKind::LessLessAssign:
    case TokenKind::GreaterGreaterAssign:
    case TokenKind::AmpersandAssign:
    case TokenKind::PipeAssign:
    case TokenKind::CaretAssign:
    case TokenKind::Equal:
    case TokenKind::NotEqual:
    case TokenKind::Less:
    case TokenKind::LessEqual:
    case TokenKind::Greater:
    case TokenKind::GreaterEqual:
    case TokenKind::LessLess:
    case TokenKind::GreaterGreater:
    case TokenKind::Ampersand:
    case TokenKind::AndAnd:
    case TokenKind::Pipe:
    case TokenKind::PipePipe:
    case TokenKind::Caret:
    case TokenKind::Tilde:
    case TokenKind::Exclamation:
    case TokenKind::Question:
    case TokenKind::Arrow:
    case TokenKind::FatArrow:
    case TokenKind::Dot:
    case TokenKind::DotDot:
    case TokenKind::DotDotDot:
    case TokenKind::Colon:
      return true;
    default:
      return false;
  }
}

DeclPtr Parser::parseDeclaration(const std::vector<Attribute>& preParsedAttributes) {
  std::string leadingDoc = peek().leadingDoc;
  std::vector<Attribute> attrs = preParsedAttributes;
  if (attrs.empty() && check(TokenKind::LBracket)) {
    attrs = parseAttributes();
  }

  Location loc = peek().loc;
  DeclPtr decl = nullptr;
  if (check(TokenKind::KwStruct)) {
    advance();
    decl = parseStructDecl();
  } else if (check(TokenKind::KwUnion)) {
    advance();
    decl = parseUnionDecl();
  } else if (check(TokenKind::KwEnum)) {
    advance();
    decl = parseEnumDecl();
  } else if (check(TokenKind::KwType)) {
    advance();
    decl = parseTypeAliasDecl();
  } else {
    decl = parseFunctionDecl(attrs);
  }

  if (decl) {
    if (decl->doc.empty() && !leadingDoc.empty()) {
      decl->doc = leadingDoc;
    }
    if (!attrs.empty()) {
      decl->attributes = attrs;
    }
  }
  return decl;
}

DeclPtr Parser::parseStructDecl() {
  Location loc = previous().loc;
  std::string declDoc = previous().leadingDoc;
  Token nameTok = consume(TokenKind::Identifier, "Expected struct name");
  std::string name = nameTok.lexeme;
  while (match(TokenKind::DoubleColon)) {
    Token memberTok = consume(TokenKind::Identifier,
                              "Expected identifier after '::' in struct name");
    name += "::" + memberTok.lexeme;
  }
  std::vector<std::string> typeParams;
  std::map<std::string, TypeASTPtr> constParamTypes;

  if (match(TokenKind::Less)) {
    while (!isAtEnd() && !check(TokenKind::Greater)) {
      if (!parseGenericParamItem(typeParams, constParamTypes, false)) {
        error(peek().loc, "Expected generic type parameter name");
        break;
      }
      if (!match(TokenKind::Comma)) break;
    }
    consume(TokenKind::Greater, "Expected '>' after generic type parameters");
  }

  consume(TokenKind::LBrace, "Expected '{' to start struct body");
  std::vector<StructField> fields;
  std::vector<std::shared_ptr<TypeAliasDeclAST>> typeAliases;

  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    const size_t loopStart = m_current;
    if (match(TokenKind::KwType)) {
      auto alias = std::dynamic_pointer_cast<TypeAliasDeclAST>(
          parseTypeAliasDecl());
      if (alias) {
        typeAliases.push_back(std::move(alias));
      }
      if (m_current == loopStart) advance();
      continue;
    }
    std::string fieldDoc = peek().leadingDoc;
    TypeASTPtr fType = parseType();
    if (!fType && m_current == loopStart) {
      advance();
      continue;
    }
    std::string fieldName;
    if (fType && !fType->declName.empty()) {
      fieldName = fType->declName;
    } else {
      Token fName = consume(TokenKind::Identifier, "Expected struct field name");
      fieldName = fName.lexeme;
    }
    if (!match(TokenKind::Semicolon) && !check(TokenKind::RBrace)) {
      consume(TokenKind::Semicolon,
              "Expected ';' after struct field declaration");
    }
    fields.push_back({fieldName, fType, fieldDoc});
    if (m_current == loopStart) {
      advance();
    }
  }

  consume(TokenKind::RBrace, "Expected '}' after struct body");
  auto res = std::make_shared<StructDeclAST>(loc, name, typeParams, fields,
                                             typeAliases);
  res->constParamTypes = std::move(constParamTypes);
  res->doc = declDoc;
  return res;
}

DeclPtr Parser::parseUnionDecl() {
  Location loc = previous().loc;
  std::string declDoc = previous().leadingDoc;
  Token nameTok = consume(TokenKind::Identifier, "Expected union name");
  std::string name = nameTok.lexeme;
  while (match(TokenKind::DoubleColon)) {
    Token memberTok = consume(TokenKind::Identifier,
                              "Expected identifier after '::' in union name");
    name += "::" + memberTok.lexeme;
  }
  std::vector<std::string> typeParams;
  std::map<std::string, TypeASTPtr> constParamTypes;

  if (match(TokenKind::Less)) {
    while (!isAtEnd() && !check(TokenKind::Greater)) {
      if (!parseGenericParamItem(typeParams, constParamTypes, false)) {
        error(peek().loc, "Expected generic type parameter name");
        break;
      }
      if (!match(TokenKind::Comma)) break;
    }
    consume(TokenKind::Greater, "Expected '>' after generic type parameters");
  }

  consume(TokenKind::LBrace, "Expected '{' to start union body");
  std::vector<TypeASTPtr> variants;

  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    const size_t loopStart = m_current;
    TypeASTPtr vType = parseType();
    if (vType) {
      variants.push_back(std::move(vType));
    }
    if (!match(TokenKind::Comma)) {
      if (m_current == loopStart) advance();
      break;
    }
  }

  consume(TokenKind::RBrace, "Expected '}' after union body");
  match(TokenKind::Semicolon);
  auto res = std::make_shared<UnionDeclAST>(loc, name, typeParams, std::move(variants));
  res->constParamTypes = std::move(constParamTypes);
  res->doc = declDoc;
  return res;
}

DeclPtr Parser::parseEnumDecl() {
  Location loc = previous().loc;
  std::string declDoc = previous().leadingDoc;
  Token nameTok = consume(TokenKind::Identifier, "Expected enum name");
  std::string name = nameTok.lexeme;
  while (match(TokenKind::DoubleColon)) {
    Token memberTok = consume(TokenKind::Identifier,
                              "Expected identifier after '::' in enum name");
    name += "::" + memberTok.lexeme;
  }
  consume(TokenKind::LBrace, "Expected '{' to start enum body");

  std::vector<std::string> enums;
  std::vector<EnumMember> members;
  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    const size_t loopStart = m_current;
    std::string memberDoc = peek().leadingDoc;
    Token itemTok =
        consume(TokenKind::Identifier, "Expected enum member identifier");
    enums.push_back(itemTok.lexeme);
    members.push_back({itemTok.lexeme, memberDoc});
    match(TokenKind::Comma);
    match(TokenKind::Semicolon);
    if (m_current == loopStart) {
      advance();
    }
  }

  consume(TokenKind::RBrace, "Expected '}' after enum body");
  auto res = std::make_shared<EnumDeclAST>(loc, name, enums, members);
  res->doc = declDoc;
  return res;
}

DeclPtr Parser::parseTypeAliasDecl() {
  Location loc = previous().loc;
  std::string declDoc = previous().leadingDoc;
  Token nameTok =
      consume(TokenKind::Identifier, "Expected alias name after 'type'");
  std::string aliasName = nameTok.lexeme;
  std::vector<std::string> typeParams;
  std::map<std::string, TypeASTPtr> constParamTypes;
  if (match(TokenKind::Less)) {
    while (!isAtEnd() && !check(TokenKind::Greater)) {
      if (!parseGenericParamItem(typeParams, constParamTypes, false)) {
        error(peek().loc, "Expected generic type parameter name");
        break;
      }
      if (!match(TokenKind::Comma)) break;
    }
    consume(TokenKind::Greater, "Expected '>' after generic type parameters");
  }
  consume(TokenKind::Assign, "Expected '=' in type alias declaration");
  TypeASTPtr targetType = parseType();
  match(TokenKind::Semicolon);
  auto res = std::make_shared<TypeAliasDeclAST>(loc, aliasName, typeParams,
                                                targetType);
  res->constParamTypes = std::move(constParamTypes);
  res->doc = declDoc;
  return res;
}

static bool isPrimitiveTypeKeyword(TokenKind kind) {
  return kind == TokenKind::KwInt || kind == TokenKind::KwUInt ||
         kind == TokenKind::KwBool || kind == TokenKind::KwChar ||
         kind == TokenKind::KwUChar || kind == TokenKind::KwShort ||
         kind == TokenKind::KwUShort || kind == TokenKind::KwLong ||
         kind == TokenKind::KwULong || kind == TokenKind::KwFloat ||
         kind == TokenKind::KwDouble || kind == TokenKind::KwVoid ||
         kind == TokenKind::KwAuto;
}

DeclPtr Parser::parseFunctionDecl(const std::vector<Attribute>& attributes) {
  Location loc = peek().loc;
  std::string declDoc = peek().leadingDoc;

  std::string operatorKind;
  if (hasAttributeNamed(attributes, "infix_operator")) {
    operatorKind = "infix";
  } else if (hasAttributeNamed(attributes, "prefix_operator")) {
    operatorKind = "prefix";
  } else if (hasAttributeNamed(attributes, "postfix_operator")) {
    operatorKind = "postfix";
  } else if (hasAttributeNamed(attributes, "assign_operator")) {
    operatorKind = "assign";
  } else if (hasAttributeNamed(attributes, "index_operator")) {
    operatorKind = "index";
  }

  const bool previousOperatorReturn = m_parsingOperatorReturnType;
  m_parsingOperatorReturnType = !operatorKind.empty();
  TypeASTPtr returnType = parseType();
  m_parsingOperatorReturnType = previousOperatorReturn;

  std::string funcName;
  std::string ownerType;
  std::vector<std::string> typeParams;
  std::map<std::string, TypeASTPtr> constParamTypes;

  std::string currentName;
  if (!operatorKind.empty()) {
    if (check(TokenKind::QuotedOperator)) {
      currentName = advance().lexeme;
    } else if (check(TokenKind::Identifier) ||
               isPrimitiveTypeKeyword(peek().kind)) {
      currentName = advance().lexeme;
    } else if (isOperatorNameToken(peek().kind)) {
      error(peek().loc,
            "Operator symbols must be quoted with backticks in declarations, "
            "e.g. `*`, but are used without backticks");
      currentName = advance().lexeme;
    } else {
      Token opTok = consume(
          TokenKind::Identifier,
          "Expected operator name in operator function declaration");
      currentName = opTok.lexeme;
    }
    if (currentName.empty()) {
      error(loc, "Operator declaration is missing its symbol");
    }
    if (operatorKind == "infix") {
      m_declaredInfixOperators.insert(currentName);
    } else if (operatorKind == "prefix") {
      m_declaredPrefixOperators.insert(currentName);
    } else if (operatorKind == "postfix") {
      m_declaredPostfixOperators.insert(currentName);
    }
  } else {
    Token firstIdent;
    if (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind)) {
      firstIdent = advance();
    } else {
      firstIdent = consume(TokenKind::Identifier,
                           "Expected function name or static method owner name");
    }
    if (declDoc.empty() && !firstIdent.leadingDoc.empty()) {
      declDoc = firstIdent.leadingDoc;
    }
    currentName = firstIdent.lexeme;

    while (match(TokenKind::DoubleColon)) {
      Token nextIdent;
      if (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind)) {
        nextIdent = advance();
      } else {
        nextIdent =
            consume(TokenKind::Identifier, "Expected identifier after '::'");
      }
      if (!ownerType.empty()) ownerType += "::";
      ownerType += currentName;
      currentName = nextIdent.lexeme;
    }
  }

  if (check(TokenKind::Less)) {
    size_t savedPos = m_current;
    size_t savedErrCount = m_errors.size();
    advance();  // consume '<'
    std::vector<std::string> tParams;
    std::map<std::string, TypeASTPtr> tConstParams;
    bool validGen = true;
    while (!isAtEnd() && !check(TokenKind::Greater)) {
      size_t beforeItem = m_errors.size();
      if (!parseGenericParamItem(tParams, tConstParams, true) ||
          m_errors.size() != beforeItem) {
        validGen = false;
        break;
      }
      if (!match(TokenKind::Comma)) break;
    }

    if (validGen && match(TokenKind::Greater)) {
      if (match(TokenKind::DoubleColon)) {
        if (!ownerType.empty()) ownerType += "::";
        ownerType += currentName;
        Token methodIdent = consume(TokenKind::Identifier,
                                    "Expected static method name after '::'");
        funcName = methodIdent.lexeme;
        typeParams = tParams;
        constParamTypes = std::move(tConstParams);

        if (match(TokenKind::Less)) {
          while (!isAtEnd() && !check(TokenKind::Greater)) {
            if (!parseGenericParamItem(typeParams, constParamTypes, true)) {
              error(peek().loc, "Expected template parameter name");
              break;
            }
            if (!match(TokenKind::Comma)) break;
          }
          consume(TokenKind::Greater, "Expected '>' after template parameters");
        }
      } else {
        funcName = currentName;
        typeParams = tParams;
        constParamTypes = std::move(tConstParams);
      }
    } else {
      m_current = savedPos;
      m_errors.resize(savedErrCount);
      funcName = currentName;
    }
  } else {
    funcName = currentName;
  }

  consume(TokenKind::LParen, "Expected '(' for function parameter list");
  std::vector<ParamDecl> params;
  while (!isAtEnd() && !check(TokenKind::RParen)) {
    match(TokenKind::Dot);

    TypeASTPtr pType = parseType();
    bool isVariadicParam = match(TokenKind::DotDotDot);
    if (isVariadicParam) {
      auto variadicType = std::make_shared<TypeASTNode>(
          pType ? pType->loc : peek().loc,
          pType ? (pType->name + "[]") : "auto[]");
      variadicType->isSlice = true;
      variadicType->elementType = pType;
      pType = variadicType;
    }

    std::string pName;
    if (pType && !pType->declName.empty()) {
      pName = pType->declName;
    } else if (check(TokenKind::RParen) || check(TokenKind::Comma) ||
               check(TokenKind::DotDotDot)) {
      pName = "_arg" + std::to_string(params.size());
    } else {
      Token pNameTok =
          consume(TokenKind::Identifier, "Expected parameter name");
      pName = pNameTok.lexeme;
    }
    params.push_back({pName, pType, isVariadicParam});
    if (!match(TokenKind::Comma)) break;
  }
  consume(TokenKind::RParen, "Expected ')' after function parameters");

  ExprPtr bodyExpr = nullptr;
  bool isShorthand = false;

  if (match(TokenKind::Semicolon)) {
    bodyExpr = nullptr;
  } else if (match(TokenKind::FatArrow)) {
    isShorthand = true;
    const bool previousStop = m_stopPostfixAtNewline;
    m_stopPostfixAtNewline = true;
    bodyExpr = parseExpression();
    m_stopPostfixAtNewline = previousStop;
    match(TokenKind::Semicolon);  // optional semicolon for shorthand
  } else if (check(TokenKind::LBrace)) {
    bodyExpr = parseBlockExpression();
  } else {
    error(peek().loc, "Expected function body ('=>' or '{') or ';'");
  }

  auto funcDecl = std::make_shared<FunctionDeclAST>(
      loc, funcName, ownerType, typeParams, params, returnType, bodyExpr,
      isShorthand);
  funcDecl->constParamTypes = std::move(constParamTypes);
  funcDecl->doc = declDoc;
  funcDecl->endLoc = previous().loc;
  return funcDecl;
}

StmtPtr Parser::parseStatement() {
  Location loc = peek().loc;

  if (isAttributeNext()) {
    std::vector<Attribute> attrs = parseAttributes();
    StmtPtr inner = parseStatement();
    if (auto vDecl = std::dynamic_pointer_cast<VarDeclStmtAST>(inner)) {
      vDecl->attributes.insert(vDecl->attributes.begin(), attrs.begin(),
                               attrs.end());
    } else if (auto sbDecl =
                   std::dynamic_pointer_cast<StructuralBindingStmtAST>(inner)) {
      sbDecl->attributes.insert(sbDecl->attributes.begin(), attrs.begin(),
                                attrs.end());
    }
    return inner;
  }

  if (check(TokenKind::KwConst)) {
    if (peekNext().kind == TokenKind::KwStatic) {
      advance();
      advance();
      StmtPtr stmt = parseVarDeclStmt(false, true);
      auto applyLeadingConst = [](TypeASTPtr t, auto& self) -> void {
        if (!t) return;
        if (t->isPointer && t->pointerBase) {
          self(t->pointerBase, self);
          return;
        }
        if ((t->isSlice || t->isArray) && t->elementType) {
          self(t->elementType, self);
          return;
        }
        t->isConst = true;
      };
      if (auto vDecl = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
        applyLeadingConst(vDecl->typeAst, applyLeadingConst);
        if (vDecl->typeAst &&
            (vDecl->typeAst->isConst ||
             (vDecl->typeAst->isArray && vDecl->typeAst->elementType &&
              vDecl->typeAst->elementType->isConst))) {
          vDecl->isConst = true;
        }
      } else if (auto sbDecl =
                     std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
        applyLeadingConst(sbDecl->typeAst, applyLeadingConst);
        sbDecl->isConst = true;
      }
      return stmt;
    }
    return parseVarDeclStmt(false, false);
  }
  if (check(TokenKind::KwStatic)) {
    advance();
    return parseVarDeclStmt(false, true);
  }
  if (check(TokenKind::KwType)) {
    advance();
    auto decl = parseTypeAliasDecl();
    if (auto aliasDecl = std::dynamic_pointer_cast<TypeAliasDeclAST>(decl)) {
      return std::make_shared<TypeAliasStmtAST>(loc, aliasDecl);
    }
  }
  if (check(TokenKind::KwReturn)) {
    advance();
    return parseReturnStmt();
  }
  if (check(TokenKind::KwYield)) {
    advance();
    return parseYieldStmt();
  }
  if (check(TokenKind::KwBreak)) {
    Location bLoc = advance().loc;
    match(TokenKind::Semicolon);
    return std::make_shared<BreakStmtAST>(bLoc);
  }
  if (check(TokenKind::KwContinue)) {
    Location cLoc = advance().loc;
    match(TokenKind::Semicolon);
    return std::make_shared<ContinueStmtAST>(cLoc);
  }
  if (check(TokenKind::KwWhile)) {
    advance();
    return parseWhileStmt();
  }
  if (check(TokenKind::KwDo)) {
    advance();
    return parseDoWhileStmt();
  }
  if (check(TokenKind::KwFor)) {
    advance();
    return parseForStmt();
  }
  if (check(TokenKind::KwDefer)) {
    advance();
    return parseDeferStmt();
  }
  if (check(TokenKind::KwIf)) {
    advance();
    ExprPtr ifExpr = parseIfExpression();
    match(TokenKind::Semicolon);
    return std::make_shared<ExprStmtAST>(loc, ifExpr);
  }

  size_t savedPos = m_current;
  size_t savedErrCount = m_errors.size();
  if ((check(TokenKind::KwInt) || check(TokenKind::KwUInt) ||
       check(TokenKind::KwBool) || check(TokenKind::KwChar) ||
       check(TokenKind::KwUChar) || check(TokenKind::KwShort) ||
       check(TokenKind::KwUShort) || check(TokenKind::KwLong) ||
       check(TokenKind::KwULong) || check(TokenKind::KwFloat) ||
       check(TokenKind::KwDouble) || check(TokenKind::KwAuto)) &&
      peekNext().kind != TokenKind::DoubleColon) {
    return parseVarDeclStmt(false);
  }

  if (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind) ||
      check(TokenKind::LParen)) {
    TypeASTPtr candidateType = parseType();
    if (candidateType && !candidateType->declName.empty()) {
      std::string varName = candidateType->declName;
      ExprPtr initExpr = nullptr;
      if (match(TokenKind::Assign)) {
        initExpr = parseExpression();
      }
      match(TokenKind::Semicolon);
      const bool candidateConst =
          candidateType->isConst ||
          (candidateType->isArray && candidateType->elementType &&
           candidateType->elementType->isConst);
      return std::make_shared<VarDeclStmtAST>(
          loc, varName, candidateType, initExpr, candidateConst);
    }
    if (candidateType &&
        (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind))) {
      std::string varName;
      if (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind)) {
        varName = advance().lexeme;
      }
      while (match(TokenKind::DoubleColon)) {
        if (check(TokenKind::Identifier) ||
            isPrimitiveTypeKeyword(peek().kind)) {
          varName += "::" + advance().lexeme;
        } else {
          Token member =
              consume(TokenKind::Identifier,
                      "Expected identifier after '::' in variable name");
          varName += "::" + member.lexeme;
        }
      }
      ExprPtr initExpr = nullptr;
      if (match(TokenKind::Assign)) {
        initExpr = parseExpression();
      } else if (candidateType->isPointer) {
        m_current = savedPos;
        m_errors.resize(savedErrCount);
        ExprPtr expr = parseExpression();
        match(TokenKind::Semicolon);
        return std::make_shared<ExprStmtAST>(loc, expr);
      }
      match(TokenKind::Semicolon);
      const bool candidateConst =
          candidateType->isConst ||
          (candidateType->isArray && candidateType->elementType &&
           candidateType->elementType->isConst);
      auto vDecl = std::make_shared<VarDeclStmtAST>(loc, varName, candidateType,
                                                    initExpr, candidateConst);
      vDecl->doc = loc.filename.empty() ? "" : peek().leadingDoc;  // assign doc
      return vDecl;
    }

    m_current = savedPos;
    m_errors.resize(savedErrCount);
  }

  ExprPtr expr = parseExpression();
  match(TokenKind::Semicolon);
  return std::make_shared<ExprStmtAST>(loc, expr);
}

StmtPtr Parser::parseVarDeclStmt(bool isConst, bool isStatic) {
  Location loc = (isConst || isStatic) ? previous().loc : peek().loc;
  std::string doc =
      (isConst || isStatic) ? previous().leadingDoc : peek().leadingDoc;
  TypeASTPtr typeAst = parseType();
  const bool effectiveConst =
      isConst ||
      (typeAst && (typeAst->isConst ||
                   (typeAst->isArray && typeAst->elementType &&
                    typeAst->elementType->isConst)));
  std::string varName;

  if (typeAst && !typeAst->declName.empty()) {
    varName = typeAst->declName;
    ExprPtr initExpr = nullptr;
    if (match(TokenKind::Assign)) {
      initExpr = parseExpression();
    }
    match(TokenKind::Semicolon);
    auto varDecl = std::make_shared<VarDeclStmtAST>(
        loc, varName, typeAst, initExpr, effectiveConst, isStatic);
    varDecl->doc = doc;
    return varDecl;
  }

  if (check(TokenKind::LParen)) {
      advance();
      std::vector<std::string> variables = {};
      Token id = consume(TokenKind::Identifier, "Expected an identifier for a variable name in structured binding");
      variables.push_back(id.lexeme);
      while (match(TokenKind::Comma)) {
          if (check(TokenKind::RParen)) break;
          id = consume(TokenKind::Identifier, "Expected an identifier for a variable name in structured binding");
          variables.push_back(id.lexeme);
      }
      consume(TokenKind::RParen, "Expected ')' after variable listing");
      consume(TokenKind::Assign, "Expected '=' after structural binding variable listing");
      auto initExpr = parseExpression();
      match(TokenKind::Semicolon);
      auto varDecl = std::make_shared<StructuralBindingStmtAST>(loc, variables, typeAst,
                                                                initExpr, effectiveConst, isStatic);
      varDecl->doc = doc;
      return varDecl;
  }

  if (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind)) {
    varName = advance().lexeme;
  } else {
    Token varNameTok =
        consume(TokenKind::Identifier, "Expected variable name in declaration");
    varName = varNameTok.lexeme;
  }
  while (match(TokenKind::DoubleColon)) {
    if (check(TokenKind::Identifier) || isPrimitiveTypeKeyword(peek().kind)) {
      varName += "::" + advance().lexeme;
    } else {
      Token member = consume(TokenKind::Identifier,
                             "Expected identifier after '::' in variable name");
      varName += "::" + member.lexeme;
    }
  }

  ExprPtr initExpr = nullptr;
  if (match(TokenKind::Assign)) {
    initExpr = parseExpression();
  }
  match(TokenKind::Semicolon);
  auto varDecl = std::make_shared<VarDeclStmtAST>(loc, varName, typeAst,
                                                  initExpr, effectiveConst, isStatic);
  varDecl->doc = doc;
  return varDecl;
}

StmtPtr Parser::parseReturnStmt() {
  Location loc = previous().loc;
  ExprPtr val = nullptr;
  if (!check(TokenKind::Semicolon)) {
    val = parseExpression();
  }
  match(TokenKind::Semicolon);
  return std::make_shared<ReturnStmtAST>(loc, val);
}

StmtPtr Parser::parseYieldStmt() {
  Location loc = previous().loc;
  ExprPtr val = parseExpression();
  match(TokenKind::Semicolon);
  return std::make_shared<YieldStmtAST>(loc, val);
}

StmtPtr Parser::parseWhileStmt() {
  Location loc = previous().loc;  // after 'while'
  consume(TokenKind::LParen, "Expected '(' after 'while'");
  ExprPtr cond = parseExpression();
  consume(TokenKind::RParen, "Expected ')' after condition");
  StmtPtr body = parseStatement();
  return std::make_shared<WhileStmtAST>(loc, cond, body);
}

StmtPtr Parser::parseDoWhileStmt() {
  Location loc = previous().loc;  // after 'do'
  StmtPtr body = parseStatement();
  consume(TokenKind::KwWhile, "Expected 'while' after 'do' body");
  consume(TokenKind::LParen, "Expected '(' after 'while'");
  ExprPtr cond = parseExpression();
  consume(TokenKind::RParen, "Expected ')' after condition");
  match(TokenKind::Semicolon);
  return std::make_shared<DoWhileStmtAST>(loc, body, cond);
}

StmtPtr Parser::parseForStmt() {
  Location loc = previous().loc;  // after 'for'
  consume(TokenKind::LParen, "Expected '(' after 'for'");

  // Check if this is a range-for loop:
  // A range-for is characterized by a colon `:` (not part of a ternary `? :`)
  // appearing at paren/bracket/brace depth 0 before any semicolon `;`.
  bool isRangeFor = false;
  int depth = 0;
  bool sawQuestion = false;
  for (size_t i = m_current; i < m_tokens.size(); ++i) {
    TokenKind k = m_tokens[i].kind;
    if (k == TokenKind::LParen || k == TokenKind::LBracket || k == TokenKind::LBrace) {
      depth++;
    } else if (k == TokenKind::RParen || k == TokenKind::RBracket || k == TokenKind::RBrace) {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0) {
      if (k == TokenKind::Semicolon) {
        break;  // Normal C-style for loop: for (init; cond; post)
      }
      if (k == TokenKind::Question) {
        sawQuestion = true;
      }
      if (k == TokenKind::Colon && !sawQuestion) {
        isRangeFor = true;
        break;
      }
    }
  }

  if (isRangeFor) {
    TypeASTPtr typeAst = nullptr;
    std::string elementName;
    std::vector<std::string> bindingNames;
    bool bindingIsConst = false;

    {
      size_t savedPos = m_current;
      bool isConstLoop = match(TokenKind::KwConst);
      if (match(TokenKind::KwAuto) && check(TokenKind::LParen)) {
        advance();
        Token idTok = consume(
            TokenKind::Identifier,
            "Expected an identifier in structured binding range-for loop");
        bindingNames.push_back(idTok.lexeme);
        while (match(TokenKind::Comma)) {
          if (check(TokenKind::RParen)) break;
          idTok = consume(
              TokenKind::Identifier,
              "Expected an identifier in structured binding range-for loop");
          bindingNames.push_back(idTok.lexeme);
        }
        consume(TokenKind::RParen,
                "Expected ')' after structured binding list");
        bindingIsConst = isConstLoop;
        elementName = "__glang_sb_iter_" + std::to_string(loc.line) + "_" +
                      std::to_string(loc.column);
      } else {
        m_current = savedPos;
      }
    }

    if (bindingNames.empty()) {
      if (check(TokenKind::KwConst) && peekNext().kind == TokenKind::KwAuto) {
        Location constLoc = advance().loc;
        advance();
        while (match(TokenKind::Ampersand) || match(TokenKind::Star)) {}
        Token idTok = consume(TokenKind::Identifier,
                              "Expected identifier after 'const auto' in range-for loop");
        typeAst = std::make_shared<TypeASTNode>(constLoc, "auto");
        typeAst->isConst = true;
        elementName = idTok.lexeme;
      } else if (check(TokenKind::KwAuto)) {
        advance();
        while (match(TokenKind::Ampersand) || match(TokenKind::Star)) {}
        Token idTok = consume(TokenKind::Identifier,
                              "Expected identifier after 'auto' in range-for loop");
        elementName = idTok.lexeme;
      } else if (check(TokenKind::Identifier) &&
                 peekNext().kind == TokenKind::Colon) {
        elementName = advance().lexeme;
      } else {
        typeAst = parseType();
        Token idTok = consume(TokenKind::Identifier,
                              "Expected variable name after type in range-for loop");
        elementName = idTok.lexeme;
      }
    }

    consume(TokenKind::Colon, "Expected ':' in range-for loop");

    ExprPtr iterable = parseExpression();
    consume(TokenKind::RParen, "Expected ')' after range-for iterable");
    StmtPtr body = parseStatement();

    if (!bindingNames.empty()) {
      auto autoTypeAst = std::make_shared<TypeASTNode>(loc, "auto");
      autoTypeAst->isConst = bindingIsConst;
      auto elemRef = std::make_shared<IdentifierExprAST>(loc, elementName);
      auto sbStmt = std::make_shared<StructuralBindingStmtAST>(
          loc, std::move(bindingNames), autoTypeAst, elemRef, bindingIsConst,
          false);
      std::vector<StmtPtr> stmts;
      stmts.push_back(sbStmt);
      if (auto es = std::dynamic_pointer_cast<ExprStmtAST>(body)) {
        if (auto blk = std::dynamic_pointer_cast<BlockExprAST>(es->expr)) {
          for (const auto& s : blk->statements) {
            stmts.push_back(s);
          }
        } else {
          stmts.push_back(body);
        }
      } else if (body) {
        stmts.push_back(body);
      }
      auto wrappedBlock = std::make_shared<BlockExprAST>(loc, std::move(stmts));
      body = std::make_shared<ExprStmtAST>(loc, wrappedBlock);
    }

    return std::make_shared<ForEachStmtAST>(loc, typeAst, elementName, iterable,
                                            body);
  }

  StmtPtr init = nullptr;
  if (!match(TokenKind::Semicolon)) {
    init = parseStatement();
  }

  ExprPtr cond = nullptr;
  if (!check(TokenKind::Semicolon)) {
    cond = parseExpression();
  }
  consume(TokenKind::Semicolon, "Expected ';' after for loop condition");

  ExprPtr post = nullptr;
  if (!check(TokenKind::RParen)) {
    post = parseExpression();
  }
  consume(TokenKind::RParen, "Expected ')' after for loop post expression");

  StmtPtr body = parseStatement();
  return std::make_shared<ForStmtAST>(loc, init, cond, post, body);
}

StmtPtr Parser::parseDeferStmt() {
  Location loc = previous().loc;
  StmtPtr deferredStmt = parseStatement();
  return std::make_shared<DeferStmtAST>(loc, deferredStmt);
}

ExprPtr Parser::parseExpression() { return parseAssignmentExpr(); }

bool Parser::isDeclaredInfixOperator() const {
  if (check(TokenKind::CustomOperator)) {
    return m_declaredPostfixOperators.count(peek().lexeme) == 0;
  }
  if (check(TokenKind::Identifier)) {
    return m_declaredInfixOperators.count(peek().lexeme) > 0;
  }
  return false;
}

bool Parser::isDeclaredPrefixOperator() const {
  if (check(TokenKind::CustomOperator)) {
    return m_declaredPostfixOperators.count(peek().lexeme) == 0;
  }
  if (check(TokenKind::Identifier)) {
    return m_declaredPrefixOperators.count(peek().lexeme) > 0 &&
           peekNext().kind != TokenKind::LParen;
  }
  return m_declaredPrefixOperators.count(peek().lexeme) > 0;
}

bool Parser::isDeclaredPostfixOperator() const {
  if (check(TokenKind::CustomOperator)) {
    return m_declaredPostfixOperators.count(peek().lexeme) > 0 ||
           (m_declaredInfixOperators.count(peek().lexeme) == 0 &&
            m_declaredPrefixOperators.count(peek().lexeme) == 0);
  }
  return m_declaredPostfixOperators.count(peek().lexeme) > 0;
}

ExprPtr Parser::parseAssignmentExpr() {
  ExprPtr left = parseLogicalOr();

  // User-defined infix operators bind looser than all built-in binary
  // operators and are left-associative. They are lowered to ordinary calls so
  // the existing overload/template machinery can resolve them.
  while (isDeclaredInfixOperator()) {
    Token opTok = advance();
    ExprPtr right = parseLogicalOr();
    auto callee = std::make_shared<IdentifierExprAST>(opTok.loc, opTok.lexeme);
    auto callExpr = std::make_shared<CallExprAST>(
        opTok.loc, callee, std::vector<TypeASTPtr>{},
        std::vector<ExprPtr>{left, right});
    callExpr->operatorKind = "infix";
    left = callExpr;
  }

  if (check(TokenKind::Assign) || check(TokenKind::PlusAssign) ||
      check(TokenKind::MinusAssign) || check(TokenKind::StarAssign) ||
      check(TokenKind::SlashAssign) || check(TokenKind::PercentAssign) ||
      check(TokenKind::LessLessAssign) ||
      check(TokenKind::GreaterGreaterAssign) ||
      (check(TokenKind::Greater) && peekNext().kind == TokenKind::GreaterEqual) ||
      check(TokenKind::AmpersandAssign) || check(TokenKind::PipeAssign) ||
      check(TokenKind::CaretAssign)) {
    Token opTok;
    if (check(TokenKind::Greater) && peekNext().kind == TokenKind::GreaterEqual) {
      Location loc = peek().loc;
      advance();
      advance();
      opTok = Token(TokenKind::GreaterGreaterAssign, ">>=", loc);
    } else {
      opTok = advance();
    }
    ExprPtr right = parseAssignmentExpr();
    return std::make_shared<AssignExprAST>(opTok.loc, left, right,
                                           opTok.lexeme);
  }
  return left;
}

ExprPtr Parser::parseLogicalOr() {
  ExprPtr expr = parseLogicalAnd();
  while (match(TokenKind::PipePipe)) {
    Location loc = previous().loc;
    ExprPtr right = parseLogicalAnd();
    expr = std::make_shared<BinaryExprAST>(loc, "||", expr, right);
  }
  return expr;
}

ExprPtr Parser::parseLogicalAnd() {
  ExprPtr expr = parseBitwiseOr();
  while (match(TokenKind::AndAnd)) {
    Location loc = previous().loc;
    ExprPtr right = parseBitwiseOr();
    expr = std::make_shared<BinaryExprAST>(loc, "&&", expr, right);
  }
  return expr;
}

ExprPtr Parser::parseBitwiseOr() {
  ExprPtr expr = parseBitwiseXor();
  while (match(TokenKind::Pipe)) {
    Location loc = previous().loc;
    ExprPtr right = parseBitwiseXor();
    expr = std::make_shared<BinaryExprAST>(loc, "|", expr, right);
  }
  return expr;
}

ExprPtr Parser::parseBitwiseXor() {
  ExprPtr expr = parseBitwiseAnd();
  while (match(TokenKind::Caret)) {
    Location loc = previous().loc;
    ExprPtr right = parseBitwiseAnd();
    expr = std::make_shared<BinaryExprAST>(loc, "^", expr, right);
  }
  return expr;
}

ExprPtr Parser::parseBitwiseAnd() {
  ExprPtr expr = parseEquality();
  while (match(TokenKind::Ampersand)) {
    Location loc = previous().loc;
    ExprPtr right = parseEquality();
    expr = std::make_shared<BinaryExprAST>(loc, "&", expr, right);
  }
  return expr;
}

ExprPtr Parser::parseEquality() {
  ExprPtr expr = parseRelational();
  while (check(TokenKind::Equal) || check(TokenKind::NotEqual)) {
    Token opTok = advance();
    ExprPtr right = parseRelational();
    expr =
        std::make_shared<BinaryExprAST>(opTok.loc, opTok.lexeme, expr, right);
  }
  return expr;
}

ExprPtr Parser::parseRelational() {
  ExprPtr expr = parseRange();
  while (check(TokenKind::Less) || check(TokenKind::LessEqual) ||
         check(TokenKind::Greater) || check(TokenKind::GreaterEqual)) {
    Token opTok = advance();
    ExprPtr right = parseRange();
    expr =
        std::make_shared<BinaryExprAST>(opTok.loc, opTok.lexeme, expr, right);
  }
  return expr;
}

ExprPtr Parser::parseRange() {
  ExprPtr expr = parseShift();
  while (check(TokenKind::DotDot) && peekNext().kind != TokenKind::RBracket &&
         peekNext().kind != TokenKind::Arrow &&
         peekNext().kind != TokenKind::Comma &&
         peekNext().kind != TokenKind::RBrace &&
         peekNext().kind != TokenKind::RParen) {
    Token opTok = advance();
    ExprPtr right = parseShift();
    expr =
        std::make_shared<BinaryExprAST>(opTok.loc, opTok.lexeme, expr, right);
  }
  return expr;
}

ExprPtr Parser::parseShift() {
  ExprPtr expr = parseAdditive();
  while (check(TokenKind::LessLess) || check(TokenKind::GreaterGreater) ||
         (check(TokenKind::Greater) && peekNext().kind == TokenKind::Greater)) {
    Token opTok;
    if (match(TokenKind::LessLess)) {
      opTok = previous();
    } else if (match(TokenKind::GreaterGreater)) {
      opTok = previous();
    } else if (check(TokenKind::Greater) && peekNext().kind == TokenKind::Greater) {
      Location loc = peek().loc;
      advance();
      advance();
      opTok = Token(TokenKind::GreaterGreater, ">>", loc);
    } else {
      break;
    }
    ExprPtr right = parseAdditive();
    expr =
        std::make_shared<BinaryExprAST>(opTok.loc, opTok.lexeme, expr, right);
  }
  return expr;
}

ExprPtr Parser::parseAdditive() {
  ExprPtr expr = parseMultiplicative();
  while (check(TokenKind::Plus) || check(TokenKind::Minus)) {
    Token opTok = advance();
    ExprPtr right = parseMultiplicative();
    expr =
        std::make_shared<BinaryExprAST>(opTok.loc, opTok.lexeme, expr, right);
  }
  return expr;
}

ExprPtr Parser::parseMultiplicative() {
  ExprPtr expr = parseCast();
  while (check(TokenKind::Star) || check(TokenKind::Slash) ||
         check(TokenKind::Percent)) {
    Token opTok = advance();
    ExprPtr right = parseCast();
    expr =
        std::make_shared<BinaryExprAST>(opTok.loc, opTok.lexeme, expr, right);
  }
  return expr;
}

ExprPtr Parser::parseCast() {
  ExprPtr expr = parseUnary();
  while (match(TokenKind::KwAs)) {
    Location loc = previous().loc;
    TypeASTPtr targetType = parseType();
    expr = std::make_shared<CastExprAST>(loc, expr, targetType);
  }
  return expr;
}

ExprPtr Parser::parseUnary() {
  if (check(TokenKind::KwSizeof)) {
    Token opTok = advance();
    Location loc = opTok.loc;
    if (match(TokenKind::LParen)) {
      size_t savedPos = m_current;
      size_t savedErrCount = m_errors.size();
      TypeASTPtr typeAst = parseType();
      if (typeAst && match(TokenKind::RParen)) {
        return std::make_shared<UnaryExprAST>(loc, "sizeof", typeAst);
      }
      m_current = savedPos;
      m_errors.resize(savedErrCount);
      ExprPtr expr = parseExpression();
      consume(TokenKind::RParen, "Expected ')' after sizeof expression");
      return std::make_shared<UnaryExprAST>(loc, "sizeof", expr);
    } else {
      ExprPtr operand = parseUnary();
      return std::make_shared<UnaryExprAST>(loc, "sizeof", operand);
    }
  }

  if (check(TokenKind::CustomOperator) ||
      (check(TokenKind::Identifier) && isDeclaredPrefixOperator())) {
    Token opTok = advance();
    ExprPtr operand = parseUnary();
    return std::make_shared<UnaryExprAST>(opTok.loc, opTok.lexeme, operand);
  }

  if (check(TokenKind::Minus) || check(TokenKind::Plus) ||
      check(TokenKind::Exclamation) || check(TokenKind::Tilde) ||
      check(TokenKind::Ampersand) || check(TokenKind::Star) ||
      check(TokenKind::PlusPlus) || check(TokenKind::MinusMinus)) {
    Token opTok = advance();
    // Recursively parse unary to handle chained operators like **v or -*x
    ExprPtr operand = parseUnary();
    return std::make_shared<UnaryExprAST>(opTok.loc, opTok.lexeme, operand);
  }
  return parsePostfix();
}

ExprPtr Parser::parsePostfix() {
  ExprPtr expr = parsePrimary();

  auto startsNewLine = [&]() {
    if (!m_stopPostfixAtNewline || m_current == 0 ||
        m_current >= m_tokens.size()) {
      return false;
    }
    return peek().loc.line > m_tokens[m_current - 1].loc.line;
  };

  while (true) {
    Location loc = peek().loc;

    // A new-line `(` or `[` after a shorthand body starts the next
    // declaration (tuple return type or attribute list), not a call/index.
    if (startsNewLine() &&
        (check(TokenKind::LParen) || check(TokenKind::LBracket))) {
      break;
    }

    if (match(TokenKind::Dot)) {
      std::string mName;
      if (check(TokenKind::Identifier)) {
        mName = advance().lexeme;
      } else if (check(TokenKind::IntegerLiteral)) {
        mName = advance().lexeme;
      } else {
        error(loc, "Expected field, method name, or tuple index after '.'");
      }
      expr = std::make_shared<MemberAccessExprAST>(loc, expr, mName, false);
      // Support generic standalone/static UFCS calls: obj.fn<T>(...) and obj.fn::<T>(...)
      if (check(TokenKind::Less) ||
          (check(TokenKind::DoubleColon) && peekNext().kind == TokenKind::Less)) {
        size_t savedPos = m_current;
        size_t savedErrCount = m_errors.size();
        match(TokenKind::DoubleColon);
        if (match(TokenKind::Less)) {
          std::vector<TypeASTPtr> tArgs;
          bool validGen = true;
          while (!isAtEnd() && !check(TokenKind::Greater)) {
            size_t beforeArg = m_errors.size();
            auto t = parseTemplateArgument();
            if (t && m_errors.size() == beforeArg) {
              tArgs.push_back(t);
            } else {
              validGen = false;
              break;
            }
            if (!match(TokenKind::Comma)) break;
          }
          if (validGen && !tArgs.empty() && match(TokenKind::Greater) &&
              check(TokenKind::LParen)) {
            advance();  // consume '('
            std::vector<ExprPtr> args;
            while (!isAtEnd() && !check(TokenKind::RParen)) {
              args.push_back(parseExpression());
              if (match(TokenKind::DotDotDot)) {
                error(previous().loc,
                      "Argument spreading is not supported; variadic arguments are packed into a slice");
              }
              if (!match(TokenKind::Comma)) break;
            }
            consume(TokenKind::RParen, "Expected ')' after call arguments");
            expr = std::make_shared<CallExprAST>(loc, expr, tArgs, args);
          } else {
            m_current = savedPos;
            if (m_errors.size() > savedErrCount) m_errors.resize(savedErrCount);
          }
        } else {
          m_current = savedPos;
          if (m_errors.size() > savedErrCount) m_errors.resize(savedErrCount);
        }
      }
    } else if (!m_inSwitchPattern && check(TokenKind::Arrow) &&
               peekNext().kind == TokenKind::Identifier) {
      advance();  // consume ->
      Token memberTok = consume(TokenKind::Identifier,
                                "Expected field or method name after '->'");
      expr = std::make_shared<MemberAccessExprAST>(loc, expr, memberTok.lexeme,
                                                   true);
      if (check(TokenKind::Less) ||
          (check(TokenKind::DoubleColon) && peekNext().kind == TokenKind::Less)) {
        size_t savedPos = m_current;
        size_t savedErrCount = m_errors.size();
        match(TokenKind::DoubleColon);
        if (match(TokenKind::Less)) {
          std::vector<TypeASTPtr> tArgs;
          bool validGen = true;
          while (!isAtEnd() && !check(TokenKind::Greater)) {
            size_t beforeArg = m_errors.size();
            auto t = parseTemplateArgument();
            if (t && m_errors.size() == beforeArg) {
              tArgs.push_back(t);
            } else {
              validGen = false;
              break;
            }
            if (!match(TokenKind::Comma)) break;
          }
          if (validGen && !tArgs.empty() && match(TokenKind::Greater) &&
              check(TokenKind::LParen)) {
            advance();  // consume '('
            std::vector<ExprPtr> args;
            while (!isAtEnd() && !check(TokenKind::RParen)) {
              args.push_back(parseExpression());
              if (match(TokenKind::DotDotDot)) {
                error(previous().loc,
                      "Argument spreading is not supported; variadic arguments are packed into a slice");
              }
              if (!match(TokenKind::Comma)) break;
            }
            consume(TokenKind::RParen, "Expected ')' after call arguments");
            expr = std::make_shared<CallExprAST>(loc, expr, tArgs, args);
          } else {
            m_current = savedPos;
            if (m_errors.size() > savedErrCount) m_errors.resize(savedErrCount);
          }
        } else {
          m_current = savedPos;
          if (m_errors.size() > savedErrCount) m_errors.resize(savedErrCount);
        }
      }
    } else if (match(TokenKind::PlusPlus)) {
      expr = std::make_shared<PostfixUnaryExprAST>(loc, "++", expr);
    } else if (match(TokenKind::MinusMinus)) {
      expr = std::make_shared<PostfixUnaryExprAST>(loc, "--", expr);
    } else if (isDeclaredPostfixOperator()) {
      Token opTok = advance();
      expr = std::make_shared<PostfixUnaryExprAST>(opTok.loc, opTok.lexeme, expr);
    } else if (match(TokenKind::LParen)) {
      // Function call or UFCS method call
      std::vector<ExprPtr> args;
      while (!isAtEnd() && !check(TokenKind::RParen)) {
        args.push_back(parseExpression());
        if (match(TokenKind::DotDotDot)) {
          error(previous().loc,
                "Argument spreading is not supported; variadic arguments are packed into a slice");
        }
        if (!match(TokenKind::Comma)) break;
      }
      consume(TokenKind::RParen, "Expected ')' after call arguments");
      auto callExpr = std::make_shared<CallExprAST>(
          loc, expr, std::vector<TypeASTPtr>{}, args);
      expr = callExpr;
    } else if (check(TokenKind::LBracket)) {
      if (isAttributeNext()) {
        break;
      }
      advance();  // consume '['
      // Indexing or slice indexing
      if (check(TokenKind::Colon) || check(TokenKind::DotDot)) {
        advance();  // consume ':' or '..'
        ExprPtr endE = nullptr;
        if (!check(TokenKind::RBracket)) {
          endE = parseExpression();
        }
        consume(TokenKind::RBracket, "Expected ']' after slice range");
        expr = std::make_shared<SliceExprAST>(loc, expr, nullptr, endE);
      } else {
        ExprPtr firstE = parseExpression();
        if (match(TokenKind::Colon) || match(TokenKind::DotDot)) {
          ExprPtr endE = nullptr;
          if (!check(TokenKind::RBracket)) {
            endE = parseExpression();
          }
          consume(TokenKind::RBracket, "Expected ']' after slice range");
          expr = std::make_shared<SliceExprAST>(loc, expr, firstE, endE);
        } else {
          consume(TokenKind::RBracket, "Expected ']' after index");
          expr = std::make_shared<IndexExprAST>(loc, expr, firstE);
        }
      }
    } else if (check(TokenKind::LBrace)) {
      if (auto callExpr = std::dynamic_pointer_cast<CallExprAST>(expr)) {
        ExprPtr trailing = parseBlockExpression();
        callExpr->arguments.push_back(trailing);
      } else if (isLambdaBlock()) {
        ExprPtr trailing = parseClosureExpression();
        std::vector<ExprPtr> args = {trailing};
        expr = std::make_shared<CallExprAST>(loc, expr,
                                             std::vector<TypeASTPtr>{}, args);
      } else {
        break;
      }
    } else {
      break;
    }
  }

  return expr;
}

ExprPtr Parser::parsePrimary() {
  Location loc = peek().loc;

  if (match(TokenKind::KwYield)) {
    return std::make_shared<YieldExprAST>(loc, parseExpression());
  }

  if (match(TokenKind::IntegerLiteral)) {
    Token tok = previous();
    ExprPtr lit = std::make_shared<IntegerLiteralExprAST>(loc, tok.lexeme);
    if (!tok.suffix.empty()) {
      auto callee = std::make_shared<IdentifierExprAST>(loc, tok.suffix);
      auto call = std::make_shared<CallExprAST>(
          loc, callee, std::vector<TypeASTPtr>{}, std::vector<ExprPtr>{lit});
      call->isUserLiteral = true;
      call->literalSuffix = tok.suffix;
      return call;
    }
    return lit;
  }
  if (match(TokenKind::FloatLiteral)) {
    Token tok = previous();
    ExprPtr lit = std::make_shared<FloatLiteralExprAST>(loc, tok.lexeme);
    if (!tok.suffix.empty()) {
      auto callee = std::make_shared<IdentifierExprAST>(loc, tok.suffix);
      auto call = std::make_shared<CallExprAST>(
          loc, callee, std::vector<TypeASTPtr>{}, std::vector<ExprPtr>{lit});
      call->isUserLiteral = true;
      call->literalSuffix = tok.suffix;
      return call;
    }
    return lit;
  }
  if (match(TokenKind::StringLiteral)) {
    Token tok = previous();
    ExprPtr lit = std::make_shared<StringLiteralExprAST>(loc, tok.lexeme);
    if (!tok.suffix.empty()) {
      auto callee = std::make_shared<IdentifierExprAST>(loc, tok.suffix);
      auto call = std::make_shared<CallExprAST>(
          loc, callee, std::vector<TypeASTPtr>{}, std::vector<ExprPtr>{lit});
      call->isUserLiteral = true;
      call->literalSuffix = tok.suffix;
      return call;
    }
    return lit;
  }
  if (match(TokenKind::SymbolLiteral)) {
    Token tok = previous();
    return std::make_shared<SymbolLiteralExprAST>(loc, tok.lexeme);
  }
  if (match(TokenKind::CharLiteral)) {
    Token tok = previous();
    ExprPtr lit = std::make_shared<CharLiteralExprAST>(loc, tok.lexeme);
    if (!tok.suffix.empty()) {
      auto callee = std::make_shared<IdentifierExprAST>(loc, tok.suffix);
      auto call = std::make_shared<CallExprAST>(
          loc, callee, std::vector<TypeASTPtr>{}, std::vector<ExprPtr>{lit});
      call->isUserLiteral = true;
      call->literalSuffix = tok.suffix;
      return call;
    }
    return lit;
  }
  if (match(TokenKind::KwTrue))
    return std::make_shared<BoolLiteralExprAST>(loc, true);
  if (match(TokenKind::KwFalse))
    return std::make_shared<BoolLiteralExprAST>(loc, false);
  if (match(TokenKind::KwNullptr))
    return std::make_shared<NullLiteralExprAST>(loc);

  if (match(TokenKind::LBracket)) {
    if (match(TokenKind::RBracket)) {
      return std::make_shared<ArrayLiteralExprAST>(loc, std::vector<ExprPtr>{});
    }
    if (match(TokenKind::Colon)) {
      consume(TokenKind::RBracket,
              "Expected ']' after ':' in empty hashmap literal");
      return std::make_shared<MapLiteralExprAST>(
          loc, std::vector<std::pair<ExprPtr, ExprPtr>>{});
    }

    ExprPtr firstExpr = parseExpression();
    if (match(TokenKind::Colon)) {
      // Hashmap literal
      ExprPtr firstVal = parseExpression();
      std::vector<std::pair<ExprPtr, ExprPtr>> entries;
      entries.push_back({firstExpr, firstVal});
      while (match(TokenKind::Comma)) {
        if (check(TokenKind::RBracket)) break;
        ExprPtr k = parseExpression();
        consume(TokenKind::Colon, "Expected ':' after key in hashmap literal");
        ExprPtr v = parseExpression();
        entries.push_back({k, v});
      }
      consume(TokenKind::RBracket,
              "Expected ']' after hashmap literal entries");
      return std::make_shared<MapLiteralExprAST>(loc, entries);
    } else {
      // Array literal
      std::vector<ExprPtr> elements;
      elements.push_back(firstExpr);
      while (match(TokenKind::Comma)) {
        if (check(TokenKind::RBracket)) break;
        elements.push_back(parseExpression());
      }
      consume(TokenKind::RBracket, "Expected ']' after array elements");
      return std::make_shared<ArrayLiteralExprAST>(loc, elements);
    }
  }

  if (check(TokenKind::KwIf)) {
    advance();
    return parseIfExpression();
  }
  if (check(TokenKind::KwSwitch)) {
    advance();
    return parseSwitchExpression();
  }
  if (check(TokenKind::LBrace)) {
    return parseBlockExpression();
  }

  // Closures e.g. `() -> x + 5` or `(a, b) -> a + b`
  if (check(TokenKind::LParen)) {
    size_t savedPos = m_current;
    advance();  // consume '('
    // Check if closure pattern
    bool isClosure = false;
    if (check(TokenKind::RParen)) {
      if (m_current + 1 < m_tokens.size() &&
          m_tokens[m_current + 1].kind == TokenKind::Arrow) {
        isClosure = true;
      }
    } else {
      // scan until RParen to see if followed by Arrow
      size_t tempPos = m_current;
      int depth = 1;
      while (tempPos < m_tokens.size() && depth > 0) {
        if (m_tokens[tempPos].kind == TokenKind::LParen)
          depth++;
        else if (m_tokens[tempPos].kind == TokenKind::RParen)
          depth--;
        tempPos++;
      }
      if (tempPos < m_tokens.size() &&
          m_tokens[tempPos].kind == TokenKind::Arrow) {
        isClosure = true;
      }
    }

    m_current = savedPos;  // restore
    if (isClosure) {
      return parseClosureExpression();
    }

    advance();  // consume '('
    if (match(TokenKind::RParen)) {
      return std::make_shared<TupleLiteralExprAST>(loc, std::vector<ExprPtr>{});
    }
    ExprPtr expr = parseExpression();
    if (match(TokenKind::Comma)) {
      std::vector<ExprPtr> elems;
      elems.push_back(expr);
      while (!isAtEnd() && !check(TokenKind::RParen)) {
        elems.push_back(parseExpression());
        if (!match(TokenKind::Comma)) break;
      }
      consume(TokenKind::RParen, "Expected ')' after tuple elements");
      return std::make_shared<TupleLiteralExprAST>(loc, elems);
    }
    consume(TokenKind::RParen, "Expected ')' after parenthesized expression");
    return expr;
  }

  // Scoped Identifiers, Generic Calls, Struct Instantiations, Identifiers
  if (check(TokenKind::Identifier) ||
      (isPrimitiveTypeKeyword(peek().kind) &&
       peekNext().kind == TokenKind::DoubleColon)) {
    Token firstIdent = advance();

    // Check `Dirs::South`, `Foo::Bar::new()`, `Foo::Bar{0}`, or
    // `Foo::FOO_OWNED_VAR`
    if (check(TokenKind::DoubleColon)) {
      std::vector<std::string> parts;
      parts.push_back(firstIdent.lexeme);
      while (match(TokenKind::DoubleColon)) {
        if (check(TokenKind::Identifier) ||
            isPrimitiveTypeKeyword(peek().kind)) {
          Token mTok = advance();
          parts.push_back(mTok.lexeme);
        } else {
          Token mTok = consume(TokenKind::Identifier,
                               "Expected member or method name after '::'");
          parts.push_back(mTok.lexeme);
        }
      }

      // Check if struct initialization e.g. `Foo::Bar{0}`
      if (check(TokenKind::LBrace)) {
        std::string fullTypeName;
        for (size_t i = 0; i < parts.size(); ++i) {
          if (i > 0) fullTypeName += "::";
          fullTypeName += parts[i];
        }
        auto structType = std::make_shared<TypeASTNode>(loc, fullTypeName);
        return parseStructInitExpression(structType);
      }

      std::string scopeName;
      for (size_t i = 0; i < parts.size() - 1; ++i) {
        if (i > 0) scopeName += "::";
        scopeName += parts[i];
      }
      std::string memberName = parts.back();

      std::vector<TypeASTPtr> tArgs;
      if (match(TokenKind::Less)) {
        while (!isAtEnd() && !check(TokenKind::Greater)) {
          tArgs.push_back(parseTemplateArgument());
          if (!match(TokenKind::Comma)) break;
        }
        consume(TokenKind::Greater, "Expected '>' after template arguments");
      }

      if (match(TokenKind::DoubleColon)) {
        Token methodName = consume(
            TokenKind::Identifier, "Expected static method name after '::'");
        if (match(TokenKind::Less)) {
          while (!isAtEnd() && !check(TokenKind::Greater)) {
            tArgs.push_back(parseTemplateArgument());
            if (!match(TokenKind::Comma)) break;
          }
          consume(TokenKind::Greater,
                  "Expected '>' after static method template arguments");
        }
        if (match(TokenKind::LParen)) {
          std::vector<ExprPtr> args;
          while (!isAtEnd() && !check(TokenKind::RParen)) {
            args.push_back(parseExpression());
            if (!match(TokenKind::Comma)) break;
          }
          consume(TokenKind::RParen,
                  "Expected ')' after arguments in static method call");
          return std::make_shared<StaticMethodCallExprAST>(
              loc, scopeName + "::" + memberName, methodName.lexeme, tArgs,
              args);
        }
        return std::make_shared<ScopedIdentifierExprAST>(
            loc, scopeName + "::" + memberName, methodName.lexeme);
      }

      if (match(TokenKind::LParen)) {
        std::vector<ExprPtr> args;
        while (!isAtEnd() && !check(TokenKind::RParen)) {
          args.push_back(parseExpression());
          if (!match(TokenKind::Comma)) break;
        }
        consume(TokenKind::RParen,
                "Expected ')' after arguments in static method call");
        return std::make_shared<StaticMethodCallExprAST>(
            loc, scopeName, memberName, tArgs, args);
      }

      if (check(TokenKind::LBrace)) {
        std::string fullTypeName = scopeName + "::" + memberName;
        auto structType = std::make_shared<TypeASTNode>(loc, fullTypeName);
        structType->templateArgs = tArgs;
        return parseStructInitExpression(structType);
      }

      return std::make_shared<ScopedIdentifierExprAST>(loc, scopeName,
                                                       memberName);
    }

    // Check generic function call, struct instantiation, or static method call
    // e.g. `List<int>::new()` or `add<int>(50, 100)`
    if (check(TokenKind::Less)) {
      size_t savedPos = m_current;
      size_t savedErrCount = m_errors.size();
      advance();  // consume '<'
      std::vector<TypeASTPtr> tArgs;
      bool validGen = true;
      while (!isAtEnd() && !check(TokenKind::Greater)) {
        size_t beforeArg = m_errors.size();
        auto t = parseTemplateArgument();
        if (t && m_errors.size() == beforeArg)
          tArgs.push_back(t);
        else {
          validGen = false;
          break;
        }
        if (!match(TokenKind::Comma)) break;
      }

      if (validGen && match(TokenKind::Greater)) {
        if (match(TokenKind::DoubleColon)) {
          // e.g. List<int>::new()
          Token memberIdent = consume(TokenKind::Identifier,
                                      "Expected static method name after '::'");

          if (match(TokenKind::Less)) {
            while (!isAtEnd() && !check(TokenKind::Greater)) {
              tArgs.push_back(parseTemplateArgument());
              if (!match(TokenKind::Comma)) break;
            }
            consume(TokenKind::Greater,
                    "Expected '>' after template arguments");
          }

          if (match(TokenKind::LParen)) {
            std::vector<ExprPtr> args;
            while (!isAtEnd() && !check(TokenKind::RParen)) {
              args.push_back(parseExpression());
              if (!match(TokenKind::Comma)) break;
            }
            consume(TokenKind::RParen,
                    "Expected ')' after arguments in static method call");
            return std::make_shared<StaticMethodCallExprAST>(
                loc, firstIdent.lexeme, memberIdent.lexeme, tArgs, args);
          }

          return std::make_shared<ScopedIdentifierExprAST>(
              loc, firstIdent.lexeme, memberIdent.lexeme);
        }

        if (check(TokenKind::LParen)) {
          advance();  // consume '('
          std::vector<ExprPtr> args;
          while (!isAtEnd() && !check(TokenKind::RParen)) {
            args.push_back(parseExpression());
            if (!match(TokenKind::Comma)) break;
          }
          consume(TokenKind::RParen, "Expected ')' after call arguments");
          auto identExpr =
              std::make_shared<IdentifierExprAST>(loc, firstIdent.lexeme);
          return std::make_shared<CallExprAST>(loc, identExpr, tArgs, args);
        }
        if (check(TokenKind::LBrace)) {
          // Struct instantiation e.g. List<T>{}
          auto structType =
              std::make_shared<TypeASTNode>(loc, firstIdent.lexeme);
          structType->templateArgs = tArgs;
          return parseStructInitExpression(structType);
        }
      }
      m_current = savedPos;  // restore if not generic call
      m_errors.resize(savedErrCount);
    }

    // Struct instantiation e.g. `List{ items: p, size: 0 }` or `List<T>{}`
    if (check(TokenKind::LBrace)) {
      auto structType = std::make_shared<TypeASTNode>(loc, firstIdent.lexeme);
      return parseStructInitExpression(structType);
    }

    return std::make_shared<IdentifierExprAST>(loc, firstIdent.lexeme);
  }

  if (check(TokenKind::QuotedOperator)) {
    error(loc,
          "Quoted operator names are only valid in declarations; use the bare "
          "operator in expressions");
    advance();  // recover
    return std::make_shared<IntegerLiteralExprAST>(loc, "0");
  }

  error(loc, "Unexpected token in expression: " + peek().lexeme);
  advance();  // recover
  return std::make_shared<IntegerLiteralExprAST>(loc, "0");
}

ExprPtr Parser::parseIfExpression() {
  Location loc = previous().loc;  // after 'if'
  consume(TokenKind::LParen, "Expected '(' after 'if'");

  StmtPtr initDecl = nullptr;
  ExprPtr cond = nullptr;

  // Support if-declarations:
  //   if (auto foo = expr) { ... }
  //   if (Foo* foo = expr) { ... }
  //   if (const auto foo = expr; foo != nullptr) { ... }
  //   if (auto (a, b) = expr; cond) { ... }
  {
    size_t savedPos = m_current;
    size_t savedErrs = m_errors.size();
    Location declLoc = peek().loc;
    bool isConst = match(TokenKind::KwConst);
    TypeASTPtr declType = nullptr;
    bool typeOk = false;
    bool matchedAuto = false;
    if (match(TokenKind::KwAuto)) {
      typeOk = true;
      matchedAuto = true;
    } else {
      declType = parseType();
      typeOk = (declType != nullptr && m_errors.size() == savedErrs);
    }

    if (matchedAuto && check(TokenKind::LParen)) {
      advance();
      std::vector<std::string> variables;
      Token idTok = consume(
          TokenKind::Identifier,
          "Expected an identifier for a variable name in structured binding");
      variables.push_back(idTok.lexeme);
      while (match(TokenKind::Comma)) {
        if (check(TokenKind::RParen)) break;
        idTok = consume(
            TokenKind::Identifier,
            "Expected an identifier for a variable name in structured binding");
        variables.push_back(idTok.lexeme);
      }
      consume(TokenKind::RParen, "Expected ')' after variable listing");
      consume(TokenKind::Assign,
              "Expected '=' after structural binding variable listing");
      ExprPtr initExpr = parseExpression();
      auto autoTypeAst = std::make_shared<TypeASTNode>(declLoc, "auto");
      autoTypeAst->isConst = isConst;
      initDecl = std::make_shared<StructuralBindingStmtAST>(
          declLoc, std::move(variables), autoTypeAst, initExpr, isConst, false);
      consume(TokenKind::Semicolon,
              "Expected ';' and condition after structural binding in 'if'");
      cond = parseExpression();
    } else if (typeOk && check(TokenKind::Identifier) &&
               peekNext().kind == TokenKind::Assign) {
      Token nameTok = advance();
      advance();  // consume '='
      ExprPtr initExpr = parseExpression();
      initDecl = std::make_shared<VarDeclStmtAST>(
          declLoc, nameTok.lexeme, declType, initExpr, isConst, false);
      if (match(TokenKind::Semicolon)) {
        cond = parseExpression();
      } else {
        cond = std::make_shared<IdentifierExprAST>(nameTok.loc, nameTok.lexeme);
      }
    } else {
      m_current = savedPos;
      m_errors.resize(savedErrs);
    }
  }

  if (!initDecl) {
    cond = parseExpression();
  }

  consume(TokenKind::RParen, "Expected ')' after condition");

  ExprPtr thenB = parseExpression();
  ExprPtr elseB = nullptr;

  if (check(TokenKind::Semicolon) &&
      m_current + 1 < m_tokens.size() &&
      m_tokens[m_current + 1].kind == TokenKind::KwElse) {
    advance();
  }
  if (match(TokenKind::KwElse)) {
    elseB = parseExpression();
  }

  return std::make_shared<IfExprAST>(loc, cond, thenB, elseB, initDecl);
}

PatternPtr Parser::parsePattern(bool isTopLevel) {
  auto isPatternTerminator = [](TokenKind k) {
    return k == TokenKind::Arrow || k == TokenKind::Comma ||
           k == TokenKind::RBrace || k == TokenKind::RBracket ||
           k == TokenKind::RParen;
  };
  auto isBuiltinPrimitiveName = [](const std::string& n) {
    return n == "void" || n == "bool" || n == "char" || n == "uchar" ||
           n == "short" || n == "ushort" || n == "int" || n == "uint" ||
           n == "long" || n == "ulong" || n == "float" || n == "double" ||
           n == "auto";
  };

  Location loc = peek().loc;

  // 1. Wildcard `_`
  if (check(TokenKind::Identifier) && peek().lexeme == "_" &&
      isPatternTerminator(peekNext().kind)) {
    advance();
    auto pat = std::make_shared<PatternAST>();
    pat->loc = loc;
    pat->kind = PatternKind::Wildcard;
    return pat;
  }

  // 2. Array / slice pattern: `[]`, `[1, 2, 3, a, 5]`, `[first, ...rest]`
  if (match(TokenKind::LBracket)) {
    auto pat = std::make_shared<PatternAST>();
    pat->loc = loc;
    pat->kind = PatternKind::Array;
    while (!isAtEnd() && !check(TokenKind::RBracket)) {
      if (match(TokenKind::DotDotDot) || match(TokenKind::DotDot)) {
        pat->hasRest = true;
        if (check(TokenKind::Identifier)) {
          std::string restName = advance().lexeme;
          if (restName != "_") {
            pat->restBindingName = restName;
          }
        }
        match(TokenKind::Comma);
        break;
      }
      pat->elements.push_back(parsePattern(false));
      if (!match(TokenKind::Comma)) break;
    }
    consume(TokenKind::RBracket, "Expected ']' after array pattern");
    return pat;
  }

  // 3. Tuple pattern: `(p1, p2, ...)`
  if (check(TokenKind::LParen)) {
    size_t savedPos = m_current;
    size_t savedErrs = m_errors.size();
    advance();  // consume '('
    std::vector<PatternPtr> elems;
    bool hasComma = false;
    while (!isAtEnd() && !check(TokenKind::RParen)) {
      elems.push_back(parsePattern(false));
      if (match(TokenKind::Comma)) {
        hasComma = true;
      } else {
        break;
      }
    }
    if (m_errors.size() == savedErrs && match(TokenKind::RParen) &&
        hasComma && elems.size() >= 2 && isPatternTerminator(peek().kind)) {
      auto pat = std::make_shared<PatternAST>();
      pat->loc = loc;
      pat->kind = PatternKind::Tuple;
      pat->elements = std::move(elems);
      return pat;
    }
    m_current = savedPos;
    m_errors.resize(savedErrs);
  }

  // 4. Speculatively parse a type for:
  //    - Struct destructuring: `FooBar{int a, int b}`, `FooBar{x: 1, y: b}`, `Foo{}`
  //    - Typed binding: `Foo f`, `int x`, `int* p`
  //    - Compound/primitive type-only: `int`, `Foo*`, `int[]`, `std::List<int>`
  {
    size_t savedPos = m_current;
    size_t savedErrs = m_errors.size();
    TypeASTPtr candidateType = parseType();
    if (candidateType && m_errors.size() == savedErrs) {
      // 4a. Struct destructuring `Type{...}`
      if (match(TokenKind::LBrace)) {
        auto pat = std::make_shared<PatternAST>();
        pat->loc = loc;
        pat->kind = PatternKind::Struct;
        pat->typeAst = candidateType;
        while (!isAtEnd() && !check(TokenKind::RBrace)) {
          PatternField field;
          if (check(TokenKind::Identifier) && peekNext().kind == TokenKind::Colon) {
            field.fieldName = advance().lexeme;
            advance();  // consume ':'
          }
          field.pattern = parsePattern(false);
          pat->fields.push_back(std::move(field));
          if (!match(TokenKind::Comma)) break;
        }
        consume(TokenKind::RBrace, "Expected '}' after struct pattern");
        return pat;
      }

      // 4b. Typed binding `Type name`
      if (check(TokenKind::Identifier) && isPatternTerminator(peekNext().kind)) {
        std::string bName = advance().lexeme;
        auto pat = std::make_shared<PatternAST>();
        pat->loc = loc;
        pat->kind = PatternKind::Binding;
        pat->typeAst = candidateType;
        pat->bindingName = bName;
        return pat;
      }

      // 4c. Unambiguous type-only pattern (primitive, pointer, slice, array,
      //     generic, map, function pointer, const-qualified, or tuple type)
      bool isUnambiguousType =
          candidateType->isConst || candidateType->isPointer ||
          candidateType->isSlice || candidateType->isArray ||
          candidateType->isFunctionType || candidateType->isMap ||
          candidateType->isTuple || !candidateType->templateArgs.empty() ||
          isBuiltinPrimitiveName(candidateType->name);
      if (isUnambiguousType && isPatternTerminator(peek().kind)) {
        auto pat = std::make_shared<PatternAST>();
        pat->loc = loc;
        pat->kind = PatternKind::TypeOnly;
        pat->typeAst = candidateType;
        return pat;
      }
    }
    m_current = savedPos;
    m_errors.resize(savedErrs);
  }

  // 5. Fallback: expression pattern (literal, constant, enum, bare/scoped
  //    identifier disambiguated in TypeChecker, or inclusive range `a..b`).
  ExprPtr expr = parseExpression();
  if (auto bin = std::dynamic_pointer_cast<BinaryExprAST>(expr)) {
    if (bin->op == "..") {
      auto pat = std::make_shared<PatternAST>();
      pat->loc = loc;
      pat->kind = PatternKind::Range;
      pat->expr = bin->left;
      pat->rangeEnd = bin->right;
      return pat;
    }
  }
  if (isTopLevel && check(TokenKind::Identifier) &&
      peekNext().kind == TokenKind::Arrow) {
    // Legacy untyped binding after expression (e.g. `case Foo x ->` if Foo wasn't caught above)
    std::string bName = advance().lexeme;
    auto pat = std::make_shared<PatternAST>();
    pat->loc = loc;
    pat->kind = PatternKind::Binding;
    pat->expr = expr;
    pat->bindingName = bName;
    return pat;
  }

  auto pat = std::make_shared<PatternAST>();
  pat->loc = loc;
  pat->kind = PatternKind::Value;
  pat->expr = expr;
  return pat;
}

ExprPtr Parser::parseSwitchExpression() {
  Location loc = previous().loc;  // after 'switch'
  consume(TokenKind::LParen, "Expected '(' after 'switch'");
  ExprPtr target = parseExpression();
  consume(TokenKind::RParen, "Expected ')' after switch target");

  consume(TokenKind::LBrace, "Expected '{' to start switch body");
  std::vector<SwitchCase> cases;

  auto parseBranchBody = [&]() -> ExprPtr {
    if (check(TokenKind::KwReturn)) {
      Location rLoc = advance().loc;
      ExprPtr val = nullptr;
      if (!check(TokenKind::Semicolon) && !check(TokenKind::KwCase) &&
          !check(TokenKind::KwDefault) && !check(TokenKind::RBrace)) {
        val = parseExpression();
      }
      match(TokenKind::Semicolon);
      StmtPtr retStmt = std::make_shared<ReturnStmtAST>(rLoc, val);
      return std::make_shared<BlockExprAST>(
          rLoc, std::vector<StmtPtr>{retStmt}, nullptr);
    }
    if (check(TokenKind::KwBreak)) {
      Location bLoc = advance().loc;
      match(TokenKind::Semicolon);
      StmtPtr brkStmt = std::make_shared<BreakStmtAST>(bLoc);
      return std::make_shared<BlockExprAST>(
          bLoc, std::vector<StmtPtr>{brkStmt}, nullptr);
    }
    if (check(TokenKind::KwContinue)) {
      Location cLoc = advance().loc;
      match(TokenKind::Semicolon);
      StmtPtr contStmt = std::make_shared<ContinueStmtAST>(cLoc);
      return std::make_shared<BlockExprAST>(
          cLoc, std::vector<StmtPtr>{contStmt}, nullptr);
    }
    ExprPtr caseBody = parseExpression();
    match(TokenKind::Semicolon);
    return caseBody;
  };

  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    const size_t loopStart = m_current;
    if (match(TokenKind::KwDefault)) {
      consume(TokenKind::Arrow, "Expected '->' after 'default'");
      ExprPtr caseBody = parseBranchBody();
      SwitchCase sc;
      sc.body = caseBody;
      cases.push_back(std::move(sc));
    } else {
      consume(TokenKind::KwCase, "Expected 'case' in switch expression");
      bool savedInSwitch = m_inSwitchPattern;
      m_inSwitchPattern = true;
      PatternPtr pat = parsePattern(true);
      m_inSwitchPattern = savedInSwitch;

      consume(TokenKind::Arrow, "Expected '->' after case pattern");
      ExprPtr caseBody = parseBranchBody();

      SwitchCase sc;
      sc.patternAst = pat;
      sc.body = caseBody;
      if (pat) {
        if (pat->kind == PatternKind::Value) {
          sc.pattern = pat->expr;
        } else if (pat->kind == PatternKind::Range) {
          sc.pattern = pat->expr;
          sc.rangeEnd = pat->rangeEnd;
        } else if (pat->kind == PatternKind::Binding) {
          sc.pattern = pat->expr;
          sc.patternType = pat->typeAst;
          sc.bindingName = pat->bindingName;
        } else if (pat->kind == PatternKind::TypeOnly) {
          sc.patternType = pat->typeAst;
        }
      }
      cases.push_back(std::move(sc));
    }
    if (m_current == loopStart) {
      advance();
    }
  }

  consume(TokenKind::RBrace, "Expected '}' after switch body");
  return std::make_shared<SwitchExprAST>(loc, target, cases);
}

bool Parser::isLambdaBlock() {
  if (!check(TokenKind::LBrace)) return false;
  size_t pos = m_current + 1;
  int depth = 0;
  while (pos < m_tokens.size()) {
    const auto& tok = m_tokens[pos];
    if (tok.kind == TokenKind::LParen || tok.kind == TokenKind::LBracket) {
      depth++;
    } else if (tok.kind == TokenKind::RParen ||
               tok.kind == TokenKind::RBracket) {
      if (depth > 0) depth--;
    } else if (depth == 0) {
      if (tok.kind == TokenKind::Arrow) {
        return true;
      }
      if (tok.kind == TokenKind::LBrace || tok.kind == TokenKind::RBrace ||
          tok.kind == TokenKind::Semicolon) {
        return false;
      }
    }
    pos++;
  }
  return false;
}

ExprPtr Parser::parseBlockExpression() {
  if (isLambdaBlock()) {
    return parseClosureExpression();
  }
  Location loc = peek().loc;
  consume(TokenKind::LBrace, "Expected '{' to start block expression");

  std::vector<StmtPtr> stmts;
  ExprPtr yieldValue = nullptr;
  ExprPtr lastExpr = nullptr;

  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    const size_t loopStart = m_current;
    if (check(TokenKind::KwYield)) {
      advance();  // consume yield
      yieldValue = parseExpression();
      match(TokenKind::Semicolon);
      if (check(TokenKind::RBrace)) break;
      continue;
    }

    StmtPtr stmt = parseStatement();
    stmts.push_back(stmt);

    if (auto yStmt = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
      yieldValue = yStmt->value;
    } else if (auto eStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
      lastExpr = eStmt->expr;
    }
    if (m_current == loopStart) {
      advance();
    }
  }

  consume(TokenKind::RBrace, "Expected '}' after block expression");
  return std::make_shared<BlockExprAST>(loc, stmts, yieldValue);
}

ExprPtr Parser::parseClosureExpression() {
  Location loc = peek().loc;
  const bool startsWithBrace = match(TokenKind::LBrace);

  std::vector<ClosureParam> params;
  bool hasParen = match(TokenKind::LParen);

  while (!isAtEnd() && !check(TokenKind::Arrow) &&
         (!hasParen || !check(TokenKind::RParen))) {
    TypeASTPtr pType = nullptr;
    std::string pName;
    const size_t savedPos = m_current;
    const size_t savedErrCount = m_errors.size();
    TypeASTPtr candidateType = parseType();
    if (candidateType && check(TokenKind::Identifier)) {
      pType = candidateType;
      pName = advance().lexeme;
    } else {
      m_current = savedPos;
      m_errors.resize(savedErrCount);
      if (check(TokenKind::Identifier)) {
        pName = advance().lexeme;
      } else {
        error(peek().loc, "Expected parameter in lambda declaration");
        advance();
      }
    }

    const bool inferParamType =
        (!pType || (pType->name == "auto" && !pType->isPointer &&
                    !pType->isArray && !pType->isSlice && !pType->isMap &&
                    !pType->isTuple && !pType->isFunctionType));
    if (inferParamType && pType && pType->name == "auto") {
      pType = nullptr;
    }
    params.push_back({pName, pType, inferParamType});
    if (!match(TokenKind::Comma)) break;
  }

  if (hasParen) {
    consume(TokenKind::RParen, "Expected ')' after closure parameters");
  }

  consume(TokenKind::Arrow, "Expected '->' in lambda expression");

  if (!startsWithBrace) {
    if (check(TokenKind::LBrace)) {
      ExprPtr body = parseBlockExpression();
      return std::make_shared<ClosureExprAST>(loc, params, nullptr, body);
    }
    ExprPtr exprBody = parseExpression();
    auto blockBody = std::make_shared<BlockExprAST>(
        loc, std::vector<StmtPtr>{}, exprBody);
    return std::make_shared<ClosureExprAST>(loc, params, nullptr, blockBody);
  }

  std::vector<StmtPtr> stmts;
  ExprPtr yieldValue = nullptr;
  ExprPtr lastExpr = nullptr;

  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    const size_t loopStart = m_current;
    StmtPtr stmt = parseStatement();
    stmts.push_back(stmt);

    if (auto yStmt = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
      yieldValue = yStmt->value;
    } else if (auto eStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
      lastExpr = eStmt->expr;
    }
    if (m_current == loopStart) {
      advance();
    }
  }

  consume(TokenKind::RBrace, "Expected '}' after lambda expression");

  if (!yieldValue && !stmts.empty()) {
    if (auto eStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmts.back())) {
      yieldValue = eStmt->expr;
      stmts.pop_back();
    }
  }

  ExprPtr body = std::make_shared<BlockExprAST>(loc, stmts, yieldValue);
  return std::make_shared<ClosureExprAST>(loc, params, nullptr, body);
}

ExprPtr Parser::parseStructInitExpression(TypeASTPtr structType) {
  Location loc = peek().loc;
  consume(TokenKind::LBrace, "Expected '{' for struct initialization");

  std::vector<std::pair<std::string, ExprPtr>> fields;
  size_t posIdx = 0;
  while (!isAtEnd() && !check(TokenKind::RBrace)) {
    if (check(TokenKind::Identifier) && peekNext().kind == TokenKind::Colon) {
      Token fName = advance();
      advance();  // consume ':'
      ExprPtr fVal = parseExpression();
      fields.push_back({fName.lexeme, fVal});
    } else {
      ExprPtr fVal = parseExpression();
      fields.push_back({"_pos_" + std::to_string(posIdx++), fVal});
    }
    if (!match(TokenKind::Comma)) break;
  }

  consume(TokenKind::RBrace, "Expected '}' after struct initialization");
  return std::make_shared<StructInitExprAST>(loc, structType, fields);
}

std::shared_ptr<ProgramAST> Parser::parseProgram() {
  discoverImportedOperators();
  return parseProgramImpl();
}

void Parser::discoverImportedOperators() {
  std::set<std::string> visited;
  discoverImportedOperators(visited, 0);
}

void Parser::discoverImportedOperators(std::set<std::string>& visited,
                                       int depth) {
  if (depth > 64) return;

  // Imports are syntax-level: an operator declaration in an imported module
  // must be known while the current file is parsed, because identifier-named
  // operators cannot be distinguished from ordinary identifiers otherwise.
  for (size_t i = 0; i < m_tokens.size(); ++i) {
    if (m_tokens[i].kind != TokenKind::KwImport) continue;

    size_t j = i + 1;
    while (j < m_tokens.size()) {
      if (m_tokens[j].kind != TokenKind::Identifier) break;

      std::string modPath = m_tokens[j++].lexeme;
      while (j + 1 < m_tokens.size() &&
             m_tokens[j].kind == TokenKind::Dot &&
             m_tokens[j + 1].kind == TokenKind::Identifier) {
        modPath += "." + m_tokens[j + 1].lexeme;
        j += 2;
      }

      if (visited.insert(modPath).second) {
        std::string source;
        if (loadModuleSourceForOperators(modPath, source)) {
          Lexer moduleLexer(modPath, source);
          auto moduleTokens = moduleLexer.tokenize();
          if (!moduleLexer.hasErrors()) {
            Parser moduleParser(std::move(moduleTokens));
            moduleParser.discoverImportedOperators(visited, depth + 1);
            // Parsing the module records its local operator declarations.
            // Errors here are intentionally ignored; the main pipeline will
            // report real module diagnostics later.
            moduleParser.parseProgramImpl();
            m_declaredInfixOperators.insert(
                moduleParser.m_declaredInfixOperators.begin(),
                moduleParser.m_declaredInfixOperators.end());
            m_declaredPrefixOperators.insert(
                moduleParser.m_declaredPrefixOperators.begin(),
                moduleParser.m_declaredPrefixOperators.end());
            m_declaredPostfixOperators.insert(
                moduleParser.m_declaredPostfixOperators.begin(),
                moduleParser.m_declaredPostfixOperators.end());
          }
        }
      }

      // Selective symbol lists never include operators; operator declarations
      // are always imported wholesale with the module.
      if (j < m_tokens.size() && m_tokens[j].kind == TokenKind::Colon) {
        ++j;
        while (j < m_tokens.size() &&
               m_tokens[j].kind == TokenKind::Identifier) {
          ++j;
          if (j < m_tokens.size() && m_tokens[j].kind == TokenKind::Comma) {
            ++j;
            continue;
          }
          break;
        }
      }

      if (j < m_tokens.size() && m_tokens[j].kind == TokenKind::Comma) {
        ++j;
        continue;
      }
      break;
    }
  }
}

std::shared_ptr<ProgramAST> Parser::parseProgramImpl() {
  Location programLoc =
      !m_tokens.empty() ? m_tokens[0].loc : Location("unknown", 1, 1);
  auto program = std::make_shared<ProgramAST>(programLoc);

  while (!isAtEnd()) {
    const size_t loopStart = m_current;
    if (check(TokenKind::KwImport)) {
      advance();
      program->imports.push_back(parseImport());
    } else {
      std::vector<Attribute> attributes;
      if (isAttributeNext()) {
        attributes = parseAttributes();
      }

      if (check(TokenKind::KwStruct) || check(TokenKind::KwUnion) ||
          check(TokenKind::KwEnum) || check(TokenKind::KwType)) {
        auto decl = parseDeclaration();
        if (decl && !attributes.empty()) decl->attributes = attributes;
        program->declarations.push_back(decl);
      } else {
        // Functions or top level statements / variable declarations
        const bool operatorDeclaration =
            hasAttributeNamed(attributes, "infix_operator") ||
            hasAttributeNamed(attributes, "prefix_operator") ||
            hasAttributeNamed(attributes, "postfix_operator") ||
            hasAttributeNamed(attributes, "assign_operator") ||
            hasAttributeNamed(attributes, "index_operator");
        size_t savedPos = m_current;
        size_t savedErrCount = m_errors.size();
        bool isFuncDecl = false;
        while (check(TokenKind::KwStatic) || check(TokenKind::KwConst)) {
          advance();
        }
        TypeASTPtr t = parseType();
        if (t) {
          if (operatorDeclaration) {
            isFuncDecl = true;
          } else if (check(TokenKind::Identifier) ||
                     check(TokenKind::DoubleColon) ||
                     isPrimitiveTypeKeyword(peek().kind)) {
            while (check(TokenKind::Identifier) ||
                   check(TokenKind::DoubleColon) ||
                   isPrimitiveTypeKeyword(peek().kind)) {
              advance();
            }
            if (check(TokenKind::LParen) || check(TokenKind::Less)) {
              isFuncDecl = true;
            }
          }
        }
        m_current = savedPos;
        m_errors.resize(savedErrCount);

        if (isFuncDecl) {
          auto decl = parseDeclaration(attributes);
          if (decl && !attributes.empty()) decl->attributes = attributes;
          program->declarations.push_back(decl);
        } else {
          auto stmt = parseStatement();
          if (stmt && !attributes.empty()) {
            if (auto vDecl = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
              vDecl->attributes.insert(vDecl->attributes.begin(),
                                       attributes.begin(), attributes.end());
            } else if (auto sbDecl =
                           std::dynamic_pointer_cast<StructuralBindingStmtAST>(
                               stmt)) {
              sbDecl->attributes.insert(sbDecl->attributes.begin(),
                                        attributes.begin(), attributes.end());
            }
          }
          program->topStatements.push_back(stmt);
        }
      }
    }
    if (m_current == loopStart) {
      advance();
    }
  }

  return program;
}

}  // namespace Glang
